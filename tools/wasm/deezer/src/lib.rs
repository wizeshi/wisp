//! Deezer BF_CBC_STRIPE WASM cipher module implementing wisp's generic WASM Cipher ABI.

mod blowfish;

use blowfish::Blowfish;
use std::alloc::{alloc, dealloc, Layout};
use std::collections::HashMap;
use std::slice;
use std::sync::{Mutex, OnceLock};

const DEFAULT_STRIPE_SIZE: usize = 2048;
const DEFAULT_STRIPE_INTERVAL: usize = 3;

struct DeezerSession {
    cipher: Blowfish,
    iv: [u8; 8],
    stripe_size: usize,
    stripe_interval: usize,
}

struct CipherState {
    next_handle: i32,
    handles: HashMap<i32, DeezerSession>,
}

fn state() -> &'static Mutex<CipherState> {
    static STATE: OnceLock<Mutex<CipherState>> = OnceLock::new();
    STATE.get_or_init(|| {
        Mutex::new(CipherState {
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

/// Initializes a Deezer BF_CBC_STRIPE cipher session.
///
/// Config format (big-endian):
/// - 24 bytes: `key[0..16] || iv[16..24]` (defaults: `stripe_size = 2048`, `stripe_interval = 3`)
/// - 32 bytes: `key[0..16] || iv[16..24] || stripe_size: u32 BE || stripe_interval: u32 BE`
#[no_mangle]
pub extern "C" fn cipher_init(config_ptr: *const u8, config_len: usize) -> i32 {
    clear_error();
    if config_ptr.is_null() || (config_len != 24 && config_len != 32) {
        set_error(format!(
            "deezer cipher config must be 24 or 32 bytes, got {config_len}"
        ));
        return -1;
    }
    let config = unsafe { slice::from_raw_parts(config_ptr, config_len) };
    let key = &config[0..16];
    let iv: [u8; 8] = config[16..24].try_into().unwrap();
    let (stripe_size, stripe_interval) = if config_len == 32 {
        (
            u32::from_be_bytes(config[24..28].try_into().unwrap()) as usize,
            u32::from_be_bytes(config[28..32].try_into().unwrap()) as usize,
        )
    } else {
        (DEFAULT_STRIPE_SIZE, DEFAULT_STRIPE_INTERVAL)
    };
    if stripe_size == 0 || stripe_size % 8 != 0 || stripe_interval == 0 {
        set_error(format!(
            "invalid deezer stripe params: size={stripe_size}, interval={stripe_interval}"
        ));
        return -2;
    }

    let session = DeezerSession {
        cipher: Blowfish::new(key),
        iv,
        stripe_size,
        stripe_interval,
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
pub extern "C" fn cipher_decrypt(
    handle: i32,
    offset: i64,
    buf_ptr: *mut u8,
    buf_len: usize,
) -> i32 {
    clear_error();
    if offset < 0 {
        set_error("negative offset");
        return -1;
    }
    if buf_len == 0 {
        return 0;
    }
    if buf_ptr.is_null() {
        set_error("null buffer pointer");
        return -2;
    }
    let mut guard = state().lock().unwrap_or_else(|e| e.into_inner());
    let Some(session) = guard.handles.get_mut(&handle) else {
        set_error(format!("invalid cipher handle: {handle}"));
        return -3;
    };
    let offset_u64 = offset as u64;
    let stripe_size_u64 = session.stripe_size as u64;
    if offset_u64 % stripe_size_u64 != 0 {
        set_error(format!(
            "offset {offset_u64} is not aligned to stripe size {stripe_size_u64}"
        ));
        return -4;
    }

    let buf = unsafe { slice::from_raw_parts_mut(buf_ptr, buf_len) };
    let mut pos = 0usize;
    while pos + session.stripe_size <= buf.len() {
        let stripe_idx = (offset_u64 + pos as u64) / stripe_size_u64;
        if stripe_idx % (session.stripe_interval as u64) == 0 {
            session
                .cipher
                .decrypt_cbc_in_place(session.iv, &mut buf[pos..pos + session.stripe_size]);
        }
        pos += session.stripe_size;
    }
    0
}

#[no_mangle]
pub extern "C" fn cipher_free(handle: i32) {
    let mut guard = state().lock().unwrap_or_else(|e| e.into_inner());
    guard.handles.remove(&handle);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(s: &str) -> Vec<u8> {
        let b = s.as_bytes();
        (0..b.len() / 2)
            .map(|i| u8::from_str_radix(core::str::from_utf8(&b[i * 2..i * 2 + 2]).unwrap(), 16).unwrap())
            .collect()
    }

    fn encrypt_striped(key: &[u8], iv: [u8; 8], stripe_size: usize, interval: usize, plain: &[u8]) -> Vec<u8> {
        let bf = Blowfish::new(key);
        let mut out = plain.to_vec();
        let full_stripes = plain.len() / stripe_size;
        for s in 0..full_stripes {
            if s % interval == 0 {
                let start = s * stripe_size;
                bf.encrypt_cbc_in_place(iv, &mut out[start..start + stripe_size]);
            }
        }
        out
    }

    #[test]
    fn full_piecewise_and_range_seek_match_plaintext() {
        let key = hex("00112233445566778899aabbccddeeff");
        let iv_bytes = hex("0001020304050607");
        let iv: [u8; 8] = iv_bytes.clone().try_into().unwrap();
        let plain: Vec<u8> = (0..14669).map(|i| ((i * 23 + 5) & 0xff) as u8).collect();
        let encrypted = encrypt_striped(&key, iv, 2048, 3, &plain);

        // 24-byte config (default 2048 / 3)
        let mut cfg24 = Vec::new();
        cfg24.extend_from_slice(&key);
        cfg24.extend_from_slice(&iv_bytes);
        let h = cipher_init(cfg24.as_ptr(), cfg24.len());
        assert!(h > 0);

        // Full buffer including trailing 333 plaintext bytes
        let mut full = encrypted.clone();
        assert_eq!(cipher_decrypt(h, 0, full.as_mut_ptr(), full.len()), 0);
        assert_eq!(full, plain);

        // Piecewise aligned chunks
        let mut piecewise = encrypted.clone();
        let mut off = 0usize;
        for chunk_len in [2048, 4096, 2048, 4096, 2381] {
            let end = (off + chunk_len).min(piecewise.len());
            assert_eq!(
                cipher_decrypt(h, off as i64, piecewise[off..end].as_mut_ptr(), end - off),
                0
            );
            off = end;
        }
        assert_eq!(piecewise, plain);

        // Non-zero stripe-aligned seek (stripe 3..end)
        let start = 3 * 2048;
        let mut tail = encrypted[start..].to_vec();
        assert_eq!(cipher_decrypt(h, start as i64, tail.as_mut_ptr(), tail.len()), 0);
        assert_eq!(tail, plain[start..]);

        // Reject unaligned offset
        let mut dummy = [0u8; 16];
        assert!(cipher_decrypt(h, 123, dummy.as_mut_ptr(), dummy.len()) < 0);

        cipher_free(h);
    }

    #[test]
    fn rejects_invalid_configs() {
        assert!(cipher_init([0u8; 16].as_ptr(), 16) < 0);
        assert!(cipher_last_error_len() > 0);

        // 32-byte config with non-multiple-of-8 stripe size
        let mut bad32 = [0u8; 32];
        bad32[24..28].copy_from_slice(&100u32.to_be_bytes());
        bad32[28..32].copy_from_slice(&3u32.to_be_bytes());
        assert!(cipher_init(bad32.as_ptr(), bad32.len()) < 0);
    }
}
