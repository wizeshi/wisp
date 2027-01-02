//! PlayPlay v5 WASM cipher module implementing wisp's generic WASM Cipher ABI.

mod playplay;

use playplay::{Cipher, PcodeRuntime};
use std::alloc::{alloc, dealloc, Layout};
use std::collections::HashMap;
use std::slice;
use std::sync::{Mutex, OnceLock};

struct CipherState {
    next_handle: i32,
    runtime: Option<PcodeRuntime>,
    handles: HashMap<i32, Cipher>,
}

fn state() -> &'static Mutex<CipherState> {
    static STATE: OnceLock<Mutex<CipherState>> = OnceLock::new();
    STATE.get_or_init(|| {
        Mutex::new(CipherState {
            next_handle: 1,
            runtime: None,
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

#[no_mangle]
pub extern "C" fn cipher_preload() -> i32 {
    clear_error();
    let mut guard = state().lock().unwrap_or_else(|e| e.into_inner());
    if guard.runtime.is_none() {
        match PcodeRuntime::new() {
            Ok(rt) => {
                guard.runtime = Some(rt);
            }
            Err(e) => {
                set_error(e);
                return -1;
            }
        }
    }
    if let Err(e) = playplay::preload() {
        set_error(e);
        return -1;
    }
    0
}

#[no_mangle]
pub extern "C" fn cipher_init(config_ptr: *const u8, config_len: usize) -> i32 {
    clear_error();
    if config_ptr.is_null() || config_len != 24 {
        set_error(format!(
            "playplay license must be exactly 24 bytes, got {config_len}"
        ));
        return -1;
    }
    let license = unsafe { slice::from_raw_parts(config_ptr, 24) };
    if let Err(e) = playplay::validate_license(license) {
        set_error(e);
        return -1;
    }
    let mut guard = state().lock().unwrap_or_else(|e| e.into_inner());
    let rt = match guard.runtime.as_mut() {
        Some(rt) => rt,
        None => match PcodeRuntime::new() {
            Ok(rt) => guard.runtime.insert(rt),
            Err(e) => {
                set_error(e);
                return -2;
            }
        },
    };
    let key = match rt.derive(license) {
        Ok(k) => {
            rt.reset();
            k
        }
        Err(e) => {
            rt.reset();
            set_error(e);
            return -3;
        }
    };
    let cipher = match Cipher::from_key(&key) {
        Ok(c) => c,
        Err(e) => {
            set_error(e);
            return -4;
        }
    };
    let mut handle = guard.next_handle;
    if handle <= 0 {
        handle = 1;
    }
    while guard.handles.contains_key(&handle) {
        handle = handle.checked_add(1).unwrap_or(1);
    }
    guard.next_handle = handle.checked_add(1).unwrap_or(1);
    guard.handles.insert(handle, cipher);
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
        return -3;
    }
    let mut guard = state().lock().unwrap_or_else(|e| e.into_inner());
    let Some(cipher) = guard.handles.get_mut(&handle) else {
        set_error(format!("invalid cipher handle: {handle}"));
        return -4;
    };
    let buf = unsafe { slice::from_raw_parts_mut(buf_ptr, buf_len) };
    if let Err(e) = cipher.decrypt(offset as u64, buf) {
        set_error(e);
        return -5;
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
            .map(|i| {
                u8::from_str_radix(std::str::from_utf8(&b[i * 2..i * 2 + 2]).unwrap(), 16).unwrap()
            })
            .collect()
    }

    #[test]
    fn abi_reference_vector() {
        let license = hex("0a1014f2da22259bec7c2bd1aa4e3d70c5011204b8c1648f");
        let handle = cipher_init(license.as_ptr(), license.len());
        assert!(handle > 0);
        let mut data: Vec<u8> = (0..64).map(|i| (i * 3) as u8).collect();
        let status = cipher_decrypt(handle, 0, data.as_mut_ptr(), data.len());
        assert_eq!(status, 0);
        assert_eq!(
            data,
            hex("4bffef38ce2cb20ea8209b6772a768e51d70bc9bc30c706352488b81ee31d15d799d0664caecebbeae65bde49554391b5cf7afc8f1b8348f857a7b91e11dd82e")
        );
        cipher_free(handle);
    }

    #[test]
    fn abi_piecewise_matches_whole() {
        let license = hex("0a1014f2da22259bec7c2bd1aa4e3d70c5011204b8c1648f");
        let total = 65536usize;
        let original: Vec<u8> = (0..total).map(|i| ((i * 31 + 7) & 0xff) as u8).collect();

        let h1 = cipher_init(license.as_ptr(), license.len());
        assert!(h1 > 0);
        let mut whole = original.clone();
        assert_eq!(cipher_decrypt(h1, 0, whole.as_mut_ptr(), whole.len()), 0);
        cipher_free(h1);

        let h2 = cipher_init(license.as_ptr(), license.len());
        assert!(h2 > 0);
        let mut part = original.clone();
        let mut offset = 0usize;
        while offset < total {
            let chunk_end = if offset + 4096 >= total {
                total
            } else {
                ((offset + 4096 - 8) / 16) * 16 + 8
            };
            let slice = &mut part[offset..chunk_end];
            assert_eq!(
                cipher_decrypt(h2, offset as i64, slice.as_mut_ptr(), slice.len()),
                0
            );
            offset = chunk_end;
        }
        cipher_free(h2);
        assert_eq!(part, whole);
    }

    #[test]
    fn abi_preload_and_rejects_bad_license() {
        assert_eq!(cipher_preload(), 0);
        let short = [0u8; 10];
        let handle = cipher_init(short.as_ptr(), short.len());
        assert!(handle < 0);
        assert!(cipher_last_error_len() > 0);
        let zeros = [0u8; 24];
        let handle = cipher_init(zeros.as_ptr(), zeros.len());
        assert!(handle < 0);
        assert!(cipher_last_error_len() > 0);
    }

    #[test]
    fn abi_concurrent_interleaved_handles() {
        let licenses = [
            hex("0a1014f2da22259bec7c2bd1aa4e3d70c5011204b8c1648f"),
            hex("0a10ffab10fbd495f27dc23a818acd1773aa12047089d549"),
            hex("0a10202122232425262728292a2b2c2d2e2f120401000000"),
        ];
        let total = 320_000usize;
        let original: Vec<u8> = (0..total).map(|i| ((i * 29 + 13) & 0xff) as u8).collect();

        // Compute independent whole-buffer reference outputs for each license.
        let mut refs = Vec::new();
        for lic in &licenses {
            let h = cipher_init(lic.as_ptr(), lic.len());
            assert!(h > 0);
            let mut out = original.clone();
            assert_eq!(cipher_decrypt(h, 0, out.as_mut_ptr(), out.len()), 0);
            cipher_free(h);
            refs.push(out);
        }

        // Verify the distinct licenses produce distinct keystreams.
        assert_ne!(refs[0], refs[1]);
        assert_ne!(refs[1], refs[2]);

        // Open all 3 handles concurrently and interleave seeks across block-transform boundaries.
        let handles: Vec<i32> = licenses
            .iter()
            .map(|lic| {
                let h = cipher_init(lic.as_ptr(), lic.len());
                assert!(h > 0);
                h
            })
            .collect();

        let ops: &[(usize, usize, usize)] = &[
            (0, 290_000, 12_345),
            (1, 17, 50_000),
            (2, 260_000, 40_000),
            (0, 0, 128),
            (2, 1_000, 5_000),
            (1, 270_000, 30_000),
            (0, 100_000, 180_000),
            (1, 120_000, 10_000),
            (2, 319_000, 1_000),
        ];
        for &(idx, off, len) in ops {
            let mut buf = original[off..off + len].to_vec();
            assert_eq!(
                cipher_decrypt(handles[idx], off as i64, buf.as_mut_ptr(), buf.len()),
                0
            );
            assert_eq!(buf, refs[idx][off..off + len], "mismatch for handle {idx} at {off} len {len}");
        }

        for h in handles {
            cipher_free(h);
        }
    }
}
