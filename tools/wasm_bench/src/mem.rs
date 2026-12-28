#[derive(Debug, Clone, Copy, Default)]
pub struct MemorySnapshot {
    pub working_set_bytes: u64,
    pub peak_working_set_bytes: u64,
    pub private_bytes: u64,
}

impl MemorySnapshot {
    pub fn rss_mb(self) -> f64 {
        self.working_set_bytes as f64 / (1024.0 * 1024.0)
    }

    pub fn peak_mb(self) -> f64 {
        self.peak_working_set_bytes as f64 / (1024.0 * 1024.0)
    }

    pub fn private_mb(self) -> f64 {
        self.private_bytes as f64 / (1024.0 * 1024.0)
    }
}

#[cfg(windows)]
pub fn sample_memory() -> MemorySnapshot {
    use core::ffi::c_void;
    use core::mem::size_of;

    #[repr(C)]
    #[derive(Default)]
    struct ProcessMemoryCountersEx {
        cb: u32,
        page_fault_count: u32,
        peak_working_set_size: usize,
        working_set_size: usize,
        quota_peak_paged_pool_usage: usize,
        quota_paged_pool_usage: usize,
        quota_peak_non_paged_pool_usage: usize,
        quota_non_paged_pool_usage: usize,
        pagefile_usage: usize,
        peak_pagefile_usage: usize,
        private_usage: usize,
    }

    #[link(name = "kernel32")]
    extern "system" {
        fn GetCurrentProcess() -> *mut c_void;
        fn K32GetProcessMemoryInfo(
            process: *mut c_void,
            ppsmemcounters: *mut ProcessMemoryCountersEx,
            cb: u32,
        ) -> i32;
    }

    let mut counters = ProcessMemoryCountersEx {
        cb: size_of::<ProcessMemoryCountersEx>() as u32,
        ..Default::default()
    };

    let ok = unsafe {
        K32GetProcessMemoryInfo(GetCurrentProcess(), &mut counters, counters.cb)
    };
    if ok == 0 {
        return MemorySnapshot::default();
    }

    MemorySnapshot {
        working_set_bytes: counters.working_set_size as u64,
        peak_working_set_bytes: counters.peak_working_set_size as u64,
        private_bytes: counters.private_usage as u64,
    }
}

#[cfg(target_os = "linux")]
pub fn sample_memory() -> MemorySnapshot {
    let Ok(status) = std::fs::read_to_string("/proc/self/status") else {
        return MemorySnapshot::default();
    };
    let mut rss = 0u64;
    let mut hwm = 0u64;
    let mut anon = 0u64;
    for line in status.lines() {
        let mut parts = line.split_whitespace();
        let Some(key) = parts.next() else { continue };
        let Some(val) = parts.next().and_then(|s| s.parse::<u64>().ok()) else {
            continue;
        };
        let bytes = val.saturating_mul(1024);
        match key {
            "VmRSS:" => rss = bytes,
            "VmHWM:" => hwm = bytes,
            "RssAnon:" => anon = bytes,
            _ => {}
        }
    }
    MemorySnapshot {
        working_set_bytes: rss,
        peak_working_set_bytes: hwm,
        private_bytes: anon,
    }
}

#[cfg(not(any(windows, target_os = "linux")))]
pub fn sample_memory() -> MemorySnapshot {
    MemorySnapshot::default()
}
