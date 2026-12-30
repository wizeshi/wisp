//! Qobuz segmented MP4/UUID + AES-128-CTR WASM module implementing wisp's generic `wasm-segment` ABI.

mod aes128;

use aes128::Aes128;
use std::alloc::{alloc, dealloc, Layout};
use std::collections::HashMap;
use std::slice;
use std::sync::{Mutex, OnceLock};

const DEFAULT_INIT_UUID: [u8; 16] = [
    0xc7, 0xc7, 0x5d, 0xf0, 0xfd, 0xd9, 0x51, 0xe9,
    0x8f, 0xc2, 0x29, 0x71, 0xe4, 0xac, 0xf8, 0xd2,
];

const DEFAULT_SEGMENT_UUID: [u8; 16] = [
    0x3b, 0x42, 0x12, 0x92, 0x56, 0xf3, 0x5f, 0x75,
    0x92, 0x36, 0x63, 0xb6, 0x9a, 0x1f, 0x52, 0xb2,
];

struct SegmentSession {
    aes: Option<Aes128>,
    segment_uuid: [u8; 16],
    header: Vec<u8>,
    table_bytes: Vec<u8>,
    output_buf: Vec<u8>,
}

struct SegmentState {
    next_handle: i32,
    handles: HashMap<i32, SegmentSession>,
}

fn state() -> &'static Mutex<SegmentState> {
    static STATE: OnceLock<Mutex<SegmentState>> = OnceLock::new();
    STATE.get_or_init(|| {
        Mutex::new(SegmentState {
            next_handle: 1,
            handles: HashMap::new(),
        })
    })
}

fn last_error_buf() -> &'static Mutex<Vec<u8>> {
    static ERR: OnceLock<Mutex<Vec<u8>>> = OnceLock::new();
    ERR.get_or_init(|| Mutex::new(Vec::new()))
}

fn set_error(msg: impl AsRef<str>) {
    if let Ok(mut buf) = last_error_buf().lock() {
        buf.clear();
        buf.extend_from_slice(msg.as_ref().as_bytes());
    }
}

fn clear_error() {
    if let Ok(mut buf) = last_error_buf().lock() {
        buf.clear();
    }
}

#[no_mangle]
pub extern "C" fn cipher_alloc(size: usize) -> *mut u8 {
    if size == 0 || size > isize::MAX as usize {
        return std::ptr::null_mut();
    }
    let Ok(layout) = Layout::from_size_align(size, 8) else {
        set_error("invalid allocation layout");
        return std::ptr::null_mut();
    };
    unsafe { alloc(layout) }
}

#[no_mangle]
pub extern "C" fn cipher_dealloc(ptr: *mut u8, size: usize) {
    if ptr.is_null() || size == 0 {
        return;
    }
    if let Ok(layout) = Layout::from_size_align(size, 8) {
        unsafe { dealloc(ptr, layout) };
    }
}

#[no_mangle]
pub extern "C" fn cipher_last_error_ptr() -> *const u8 {
    last_error_buf()
        .lock()
        .map(|b| b.as_ptr())
        .unwrap_or(std::ptr::null())
}

#[no_mangle]
pub extern "C" fn cipher_last_error_len() -> usize {
    last_error_buf().lock().map(|b| b.len()).unwrap_or(0)
}

fn iter_atoms(bytes: &[u8]) -> Vec<(&[u8], usize, usize)> {
    let mut out = Vec::new();
    let mut offset = 0usize;
    while offset + 8 <= bytes.len() {
        let mut size = u32::from_be_bytes(bytes[offset..offset + 4].try_into().unwrap()) as usize;
        let atom_type = &bytes[offset + 4..offset + 8];
        if size == 1 {
            size = bytes.len() - offset;
        }
        if size < 8 || offset + size > bytes.len() {
            break;
        }
        out.push((atom_type, offset, offset + size));
        offset += size;
    }
    out
}

fn parse_segment0(init_bytes: &[u8], init_uuid: &[u8; 16]) -> Result<(Vec<u8>, Vec<u8>), String> {
    for (atom_type, start, end) in iter_atoms(init_bytes) {
        if atom_type != b"uuid" || start + 24 > end {
            continue;
        }
        if &init_bytes[start + 8..start + 24] != init_uuid {
            continue;
        }
        let payload = &init_bytes[start + 24..end];
        if payload.len() < 28 {
            return Err("truncated Qobuz segment 0 uuid payload".to_string());
        }
        let header_len = u16::from_be_bytes(payload[26..28].try_into().unwrap()) as usize;
        let header_bytes = if header_len > 0 && 28 + header_len <= payload.len() {
            &payload[28..28 + header_len]
        } else {
            &payload[28..]
        };

        let mut table_offset = 28 + header_len;
        let mut table_bytes = Vec::new();
        if table_offset + 1 <= payload.len() {
            let extra = payload[table_offset] as usize;
            table_offset += 1 + extra;
            if table_offset + 2 <= payload.len() {
                let count = u16::from_be_bytes(
                    payload[table_offset..table_offset + 2].try_into().unwrap(),
                ) as usize;
                table_offset += 2;
                table_bytes.reserve(count * 8);
                for _ in 0..count {
                    if table_offset + 8 > payload.len() {
                        break;
                    }
                    let byte_len = u32::from_be_bytes(
                        payload[table_offset..table_offset + 4].try_into().unwrap(),
                    );
                    let samples = u32::from_be_bytes(
                        payload[table_offset + 4..table_offset + 8]
                            .try_into()
                            .unwrap(),
                    );
                    table_offset += 8;
                    table_bytes.extend_from_slice(&byte_len.to_le_bytes());
                    table_bytes.extend_from_slice(&samples.to_le_bytes());
                }
            }
        }

        // Look for FLAC magic 'fLaC' in candidate header
        if let Some(flac_idx) = header_bytes.windows(4).position(|w| w == b"fLaC") {
            if flac_idx + 42 <= header_bytes.len() {
                let mut flac_header = header_bytes[flac_idx..flac_idx + 42].to_vec();
                flac_header[4] |= 0x80; // Last metadata block flag
                return Ok((flac_header, table_bytes));
            }
        }
        return Ok((init_bytes.to_vec(), table_bytes));
    }

    Err("no valid Qobuz initialization atom found in segment 0".to_string())
}

fn decrypt_segment_bytes(
    aes: &Aes128,
    segment_uuid: &[u8; 16],
    segment_bytes: &[u8],
    out: &mut Vec<u8>,
) -> Result<(), String> {
    let mut uuid_start: Option<usize> = None;
    for (atom_type, start, end) in iter_atoms(segment_bytes) {
        if atom_type == b"uuid"
            && start + 24 <= end
            && &segment_bytes[start + 8..start + 24] == segment_uuid
        {
            uuid_start = Some(start);
            break;
        }
    }
    let Some(uuid_start) = uuid_start else {
        return Err("Qobuz segment UUID atom not found".to_string());
    };

    let base = uuid_start + 24;
    if base + 12 > segment_bytes.len() {
        return Err("truncated segment UUID header".to_string());
    }
    let data_offset = u32::from_be_bytes(segment_bytes[base + 4..base + 8].try_into().unwrap()) as usize;
    let iv_len = segment_bytes[base + 8] as usize;
    let count = ((segment_bytes[base + 9] as usize) << 16)
        | ((segment_bytes[base + 10] as usize) << 8)
        | (segment_bytes[base + 11] as usize);

    let data_start = uuid_start
        .checked_add(data_offset)
        .ok_or_else(|| "segment data offset overflow".to_string())?;
    let first_entry_offset = base + 12;
    let entry_size = 8 + iv_len;

    // Pass 1: validate bounds and compute exact output size.
    let mut entry_offset = first_entry_offset;
    let mut cursor = data_start;
    let mut total_bytes = 0usize;
    for _ in 0..count {
        if entry_offset + entry_size > segment_bytes.len() {
            return Err("truncated segment frame entries".to_string());
        }
        let size = u32::from_be_bytes(
            segment_bytes[entry_offset..entry_offset + 4]
                .try_into()
                .unwrap(),
        ) as usize;
        let end = cursor
            .checked_add(size)
            .ok_or_else(|| "frame offset overflow".to_string())?;
        if end > segment_bytes.len() {
            return Err("frame overruns segment data".to_string());
        }
        total_bytes = total_bytes
            .checked_add(size)
            .ok_or_else(|| "segment output size overflow".to_string())?;
        cursor = end;
        entry_offset += entry_size;
    }

    // Pass 2: decrypt directly into reusable output buffer.
    out.clear();
    out.reserve(total_bytes);
    let copy_len = iv_len.min(8);
    let mut entry_offset = first_entry_offset;
    let mut cursor = data_start;
    for _ in 0..count {
        let size = u32::from_be_bytes(
            segment_bytes[entry_offset..entry_offset + 4]
                .try_into()
                .unwrap(),
        ) as usize;
        let flags = u16::from_be_bytes(
            segment_bytes[entry_offset + 6..entry_offset + 8]
                .try_into()
                .unwrap(),
        );
        let frame_start = out.len();
        out.extend_from_slice(&segment_bytes[cursor..cursor + size]);
        if flags != 0 {
            let mut counter = [0u8; 16];
            if copy_len > 0 {
                counter[..copy_len]
                    .copy_from_slice(&segment_bytes[entry_offset + 8..entry_offset + 8 + copy_len]);
            }
            aes.decrypt_ctr_in_place(counter, &mut out[frame_start..frame_start + size]);
        }
        cursor += size;
        entry_offset += entry_size;
    }
    Ok(())
}

/// Initializes a Qobuz segmented stream session from segment 0.
///
/// Config format (lengths: 0, 16, 32, or 48 bytes):
/// - `0..16`: optional AES-128 content key
/// - `16..32`: optional init UUID (defaults to Qobuz init UUID)
/// - `32..48`: optional segment UUID (defaults to Qobuz segment UUID)
#[no_mangle]
pub extern "C" fn segment_init(
    config_ptr: *const u8,
    config_len: usize,
    init_ptr: *const u8,
    init_len: usize,
) -> i32 {
    clear_error();
    if config_len != 0 && config_len != 16 && config_len != 32 && config_len != 48 {
        set_error(format!(
            "qobuz segment config must be 0, 16, 32, or 48 bytes, got {config_len}"
        ));
        return -1;
    }
    if config_len > 0 && config_ptr.is_null() {
        set_error("null config pointer");
        return -2;
    }
    if init_len == 0 || init_ptr.is_null() {
        set_error("empty or null init segment");
        return -3;
    }

    let config = if config_len > 0 {
        unsafe { slice::from_raw_parts(config_ptr, config_len) }
    } else {
        &[]
    };
    let init_bytes = unsafe { slice::from_raw_parts(init_ptr, init_len) };

    let aes = if config_len >= 16 {
        let key: [u8; 16] = config[0..16].try_into().unwrap();
        Some(Aes128::new(key))
    } else {
        None
    };
    let init_uuid: [u8; 16] = if config_len >= 32 {
        config[16..32].try_into().unwrap()
    } else {
        DEFAULT_INIT_UUID
    };
    let segment_uuid: [u8; 16] = if config_len >= 48 {
        config[32..48].try_into().unwrap()
    } else {
        DEFAULT_SEGMENT_UUID
    };

    let (header, table_bytes) = match parse_segment0(init_bytes, &init_uuid) {
        Ok(res) => res,
        Err(e) => {
            set_error(e);
            return -4;
        }
    };

    let session = SegmentSession {
        aes,
        segment_uuid,
        header,
        table_bytes,
        output_buf: Vec::new(),
    };

    let mut guard = state().lock().unwrap_or_else(|e| e.into_inner());
    let mut handle = guard.next_handle;
    if handle <= 0 {
        handle = 1;
    }
    while guard.handles.contains_key(&handle) {
        handle = handle.checked_add(1).unwrap_or(1);
    }
    guard.next_handle = handle.checked_add(1).unwrap_or(1);
    guard.handles.insert(handle, session);
    handle
}

#[no_mangle]
pub extern "C" fn segment_header_ptr(handle: i32) -> *const u8 {
    let guard = state().lock().unwrap_or_else(|e| e.into_inner());
    guard
        .handles
        .get(&handle)
        .map(|s| s.header.as_ptr())
        .unwrap_or(std::ptr::null())
}

#[no_mangle]
pub extern "C" fn segment_header_len(handle: i32) -> usize {
    let guard = state().lock().unwrap_or_else(|e| e.into_inner());
    guard.handles.get(&handle).map(|s| s.header.len()).unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn segment_table_ptr(handle: i32) -> *const u8 {
    let guard = state().lock().unwrap_or_else(|e| e.into_inner());
    guard
        .handles
        .get(&handle)
        .map(|s| s.table_bytes.as_ptr())
        .unwrap_or(std::ptr::null())
}

#[no_mangle]
pub extern "C" fn segment_table_len(handle: i32) -> usize {
    let guard = state().lock().unwrap_or_else(|e| e.into_inner());
    guard
        .handles
        .get(&handle)
        .map(|s| s.table_bytes.len())
        .unwrap_or(0)
}

#[no_mangle]
pub extern "C" fn segment_decrypt(
    handle: i32,
    _seg_index: i32,
    in_ptr: *const u8,
    in_len: usize,
) -> i32 {
    clear_error();
    if in_len == 0 {
        return 0;
    }
    if in_ptr.is_null() {
        set_error("null segment pointer");
        return -1;
    }
    let in_bytes = unsafe { slice::from_raw_parts(in_ptr, in_len) };

    let mut guard = state().lock().unwrap_or_else(|e| e.into_inner());
    let Some(session) = guard.handles.get_mut(&handle) else {
        set_error(format!("invalid segment handle: {handle}"));
        return -2;
    };

    if let Some(ref aes) = session.aes {
        if let Err(e) = decrypt_segment_bytes(aes, &session.segment_uuid, in_bytes, &mut session.output_buf) {
            set_error(e);
            return -3;
        }
    } else {
        session.output_buf.clear();
        session.output_buf.extend_from_slice(in_bytes);
    }

    i32::try_from(session.output_buf.len()).unwrap_or_else(|_| {
        set_error("decrypted segment exceeds i32 length");
        -4
    })
}

#[no_mangle]
pub extern "C" fn segment_output_ptr(handle: i32) -> *const u8 {
    let guard = state().lock().unwrap_or_else(|e| e.into_inner());
    guard
        .handles
        .get(&handle)
        .map(|s| s.output_buf.as_ptr())
        .unwrap_or(std::ptr::null())
}

#[no_mangle]
pub extern "C" fn segment_free(handle: i32) {
    let mut guard = state().lock().unwrap_or_else(|e| e.into_inner());
    guard.handles.remove(&handle);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn build_init_segment(flac_header: &[u8; 42], table: &[(u32, u32)]) -> Vec<u8> {
        let mut payload = Vec::new();
        payload.extend_from_slice(&[0u8; 26]);
        payload.extend_from_slice(&(flac_header.len() as u16).to_be_bytes());
        payload.extend_from_slice(flac_header);
        payload.push(0u8); // extra = 0
        payload.extend_from_slice(&(table.len() as u16).to_be_bytes());
        for &(byte_len, samples) in table {
            payload.extend_from_slice(&byte_len.to_be_bytes());
            payload.extend_from_slice(&samples.to_be_bytes());
        }
        let atom_size = (8 + 16 + payload.len()) as u32;
        let mut atom = Vec::with_capacity(atom_size as usize);
        atom.extend_from_slice(&atom_size.to_be_bytes());
        atom.extend_from_slice(b"uuid");
        atom.extend_from_slice(&DEFAULT_INIT_UUID);
        atom.extend_from_slice(&payload);
        atom
    }

    fn build_media_segment(
        aes: &Aes128,
        frames: &[(&[u8], bool, [u8; 8])],
    ) -> Vec<u8> {
        let iv_len = 8u8;
        let entry_size = 8 + iv_len as usize;
        let data_offset = 24 + 12 + frames.len() * entry_size;
        let mut raw_data = Vec::new();
        let mut entries = Vec::new();
        for &(plain, encrypted, iv8) in frames {
            entries.extend_from_slice(&(plain.len() as u32).to_be_bytes());
            entries.extend_from_slice(&0u16.to_be_bytes()); // reserved
            entries.extend_from_slice(&(if encrypted { 1u16 } else { 0u16 }).to_be_bytes());
            entries.extend_from_slice(&iv8);
            let mut frame = plain.to_vec();
            if encrypted {
                let mut counter = [0u8; 16];
                counter[..8].copy_from_slice(&iv8);
                aes.decrypt_ctr_in_place(counter, &mut frame);
            }
            raw_data.extend_from_slice(&frame);
        }
        let atom_size = (data_offset + raw_data.len()) as u32;
        let mut seg = Vec::with_capacity(atom_size as usize);
        seg.extend_from_slice(&atom_size.to_be_bytes());
        seg.extend_from_slice(b"uuid");
        seg.extend_from_slice(&DEFAULT_SEGMENT_UUID);
        seg.extend_from_slice(&0u32.to_be_bytes()); // base+0..4
        seg.extend_from_slice(&(data_offset as u32).to_be_bytes()); // base+4..8
        seg.push(iv_len); // base+8
        let count = frames.len();
        seg.push(((count >> 16) & 0xff) as u8);
        seg.push(((count >> 8) & 0xff) as u8);
        seg.push((count & 0xff) as u8);
        seg.extend_from_slice(&entries);
        seg.extend_from_slice(&raw_data);
        seg
    }

    #[test]
    fn parses_init_and_decrypts_mixed_frames() {
        let key = [0x11u8; 16];
        let aes = Aes128::new(key);

        let mut flac = [0u8; 42];
        flac[0..4].copy_from_slice(b"fLaC");
        flac[4] = 0x00; // STREAMINFO without last-block flag
        for (i, b) in flac[5..].iter_mut().enumerate() {
            *b = (i + 1) as u8;
        }
        let f1: Vec<u8> = (0..100).map(|i| (i * 3) as u8).collect();
        let f2: Vec<u8> = (0..57).map(|i| (i * 7 + 9) as u8).collect();
        let seg = build_media_segment(
            &aes,
            &[
                (&f1, true, [1, 2, 3, 4, 5, 6, 7, 8]),
                (&f2, false, [0; 8]),
            ],
        );
        let table = [(157u32, 44100u32), (200u32, 44100u32)];
        let init = build_init_segment(&flac, &table);

        let h = segment_init(key.as_ptr(), key.len(), init.as_ptr(), init.len());
        assert!(h > 0);

        let header = unsafe { slice::from_raw_parts(segment_header_ptr(h), segment_header_len(h)) };
        assert_eq!(header.len(), 42);
        assert_eq!(&header[0..4], b"fLaC");
        assert_eq!(header[4], 0x80);

        let tbl = unsafe { slice::from_raw_parts(segment_table_ptr(h), segment_table_len(h)) };
        assert_eq!(tbl.len(), 16);
        assert_eq!(u32::from_le_bytes(tbl[0..4].try_into().unwrap()), 157);
        assert_eq!(u32::from_le_bytes(tbl[4..8].try_into().unwrap()), 44100);
        assert_eq!(u32::from_le_bytes(tbl[8..12].try_into().unwrap()), 200);

        let out_len = segment_decrypt(h, 1, seg.as_ptr(), seg.len());
        assert_eq!(out_len, 157);
        let out = unsafe { slice::from_raw_parts(segment_output_ptr(h), out_len as usize) };
        let mut expected = Vec::new();
        expected.extend_from_slice(&f1);
        expected.extend_from_slice(&f2);
        assert_eq!(out, expected.as_slice());

        segment_free(h);
    }
}
