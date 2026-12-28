use std::fs;
use std::path::Path;
use std::time::Instant;

use crate::mem::{sample_memory, MemorySnapshot};

pub const REF_LICENSE_1_HEX: &str = "0a1014f2da22259bec7c2bd1aa4e3d70c5011204b8c1648f";
pub const REF_LICENSE_2_HEX: &str = "0a10ffab10fbd495f27dc23a818acd1773aa12047089d549";
pub const REF_OUTPUT_HEX: &str = "4bffef38ce2cb20ea8209b6772a768e51d70bc9bc30c706352488b81ee31d15d799d0664caecebbeae65bde49554391b5cf7afc8f1b8348f857a7b91e11dd82e";

const MIN_SCRATCH_SIZE: usize = 65536;
const SEEK_COUNT: usize = 16;

pub fn decode_hex(s: &str) -> Vec<u8> {
    let b = s.as_bytes();
    (0..b.len() / 2)
        .map(|i| {
            let pair = std::str::from_utf8(&b[i * 2..i * 2 + 2]).expect("utf8 hex");
            u8::from_str_radix(pair, 16).expect("valid hex")
        })
        .collect()
}

pub trait CipherEngine {
    fn init(&mut self, license: &[u8]) -> Result<i32, String>;
    fn decrypt(&mut self, handle: i32, offset: i64, buf: &mut [u8]) -> Result<(), String>;
    fn free(&mut self, handle: i32) -> Result<(), String>;
}

// ---------- wasmtime 14.0.4 ----------

pub struct Wasmtime14Compiled {
    engine: wasmtime_14::Engine,
    module: wasmtime_14::Module,
}

pub struct Wasmtime14Runner {
    _engine: wasmtime_14::Engine,
    _module: wasmtime_14::Module,
    store: wasmtime_14::Store<()>,
    memory: wasmtime_14::Memory,
    alloc_fn: wasmtime_14::TypedFunc<i32, i32>,
    dealloc_fn: wasmtime_14::TypedFunc<(i32, i32), ()>,
    init_fn: wasmtime_14::TypedFunc<(i32, i32), i32>,
    decrypt_fn: wasmtime_14::TypedFunc<(i32, i64, i32, i32), i32>,
    free_fn: wasmtime_14::TypedFunc<i32, ()>,
    scratch_ptr: i32,
    scratch_size: usize,
}

impl Wasmtime14Compiled {
    pub fn compile(wasm_bytes: &[u8]) -> Result<Self, String> {
        let engine = wasmtime_14::Engine::default();
        let module = wasmtime_14::Module::new(&engine, wasm_bytes)
            .map_err(|e| format!("wasmtime-14 compile failed: {e}"))?;
        Ok(Self { engine, module })
    }

    pub fn instantiate(self) -> Result<Wasmtime14Runner, String> {
        let mut store = wasmtime_14::Store::new(&self.engine, ());
        let instance = wasmtime_14::Instance::new(&mut store, &self.module, &[])
            .map_err(|e| format!("wasmtime-14 instantiate failed: {e}"))?;
        let memory = instance
            .get_memory(&mut store, "memory")
            .ok_or("wasmtime-14 missing memory export")?;
        let alloc_fn = instance
            .get_typed_func::<i32, i32>(&mut store, "cipher_alloc")
            .map_err(|e| format!("wasmtime-14 missing cipher_alloc: {e}"))?;
        let dealloc_fn = instance
            .get_typed_func::<(i32, i32), ()>(&mut store, "cipher_dealloc")
            .map_err(|e| format!("wasmtime-14 missing cipher_dealloc: {e}"))?;
        let init_fn = instance
            .get_typed_func::<(i32, i32), i32>(&mut store, "cipher_init")
            .map_err(|e| format!("wasmtime-14 missing cipher_init: {e}"))?;
        let decrypt_fn = instance
            .get_typed_func::<(i32, i64, i32, i32), i32>(&mut store, "cipher_decrypt")
            .map_err(|e| format!("wasmtime-14 missing cipher_decrypt: {e}"))?;
        let free_fn = instance
            .get_typed_func::<i32, ()>(&mut store, "cipher_free")
            .map_err(|e| format!("wasmtime-14 missing cipher_free: {e}"))?;
        Ok(Wasmtime14Runner {
            _engine: self.engine,
            _module: self.module,
            store,
            memory,
            alloc_fn,
            dealloc_fn,
            init_fn,
            decrypt_fn,
            free_fn,
            scratch_ptr: 0,
            scratch_size: 0,
        })
    }
}

impl Wasmtime14Runner {
    fn ensure_scratch(&mut self, required: usize) -> Result<i32, String> {
        if required <= self.scratch_size && self.scratch_ptr != 0 {
            return Ok(self.scratch_ptr);
        }
        if self.scratch_ptr != 0 && self.scratch_size > 0 {
            let _ = self
                .dealloc_fn
                .call(&mut self.store, (self.scratch_ptr, self.scratch_size as i32));
            self.scratch_ptr = 0;
            self.scratch_size = 0;
        }
        let next = required.max(MIN_SCRATCH_SIZE);
        let ptr = self
            .alloc_fn
            .call(&mut self.store, next as i32)
            .map_err(|e| format!("wasmtime-14 cipher_alloc failed: {e}"))?;
        if ptr <= 0 {
            return Err(format!("wasmtime-14 cipher_alloc({next}) returned {ptr}"));
        }
        self.scratch_ptr = ptr;
        self.scratch_size = next;
        Ok(ptr)
    }
}

impl CipherEngine for Wasmtime14Runner {
    fn init(&mut self, license: &[u8]) -> Result<i32, String> {
        let ptr = self.ensure_scratch(license.len())?;
        self.memory
            .write(&mut self.store, ptr as usize, license)
            .map_err(|e| format!("wasmtime-14 memory write failed: {e}"))?;
        let handle = self
            .init_fn
            .call(&mut self.store, (ptr, license.len() as i32))
            .map_err(|e| format!("wasmtime-14 cipher_init trap: {e}"))?;
        if handle <= 0 {
            return Err(format!("wasmtime-14 cipher_init returned {handle}"));
        }
        Ok(handle)
    }

    fn decrypt(&mut self, handle: i32, offset: i64, buf: &mut [u8]) -> Result<(), String> {
        if buf.is_empty() {
            return Ok(());
        }
        let ptr = self.ensure_scratch(buf.len())?;
        self.memory
            .write(&mut self.store, ptr as usize, buf)
            .map_err(|e| format!("wasmtime-14 memory write failed: {e}"))?;
        let status = self
            .decrypt_fn
            .call(&mut self.store, (handle, offset, ptr, buf.len() as i32))
            .map_err(|e| format!("wasmtime-14 cipher_decrypt trap: {e}"))?;
        if status != 0 {
            return Err(format!("wasmtime-14 cipher_decrypt returned {status}"));
        }
        self.memory
            .read(&self.store, ptr as usize, buf)
            .map_err(|e| format!("wasmtime-14 memory read failed: {e}"))?;
        Ok(())
    }

    fn free(&mut self, handle: i32) -> Result<(), String> {
        self.free_fn
            .call(&mut self.store, handle)
            .map_err(|e| format!("wasmtime-14 cipher_free trap: {e}"))
    }
}

impl Drop for Wasmtime14Runner {
    fn drop(&mut self) {
        if self.scratch_ptr != 0 && self.scratch_size > 0 {
            let _ = self
                .dealloc_fn
                .call(&mut self.store, (self.scratch_ptr, self.scratch_size as i32));
        }
    }
}

// ---------- wasmi 0.31.2 ----------

pub struct Wasmi031Compiled {
    engine: wasmi_031::Engine,
    module: wasmi_031::Module,
}

pub struct Wasmi031Runner {
    _engine: wasmi_031::Engine,
    _module: wasmi_031::Module,
    store: wasmi_031::Store<()>,
    memory: wasmi_031::Memory,
    alloc_fn: wasmi_031::TypedFunc<i32, i32>,
    dealloc_fn: wasmi_031::TypedFunc<(i32, i32), ()>,
    init_fn: wasmi_031::TypedFunc<(i32, i32), i32>,
    decrypt_fn: wasmi_031::TypedFunc<(i32, i64, i32, i32), i32>,
    free_fn: wasmi_031::TypedFunc<i32, ()>,
    scratch_ptr: i32,
    scratch_size: usize,
}

impl Wasmi031Compiled {
    pub fn compile(wasm_bytes: &[u8]) -> Result<Self, String> {
        let engine = wasmi_031::Engine::default();
        let module = wasmi_031::Module::new(&engine, wasm_bytes)
            .map_err(|e| format!("wasmi-0.31 compile failed: {e}"))?;
        Ok(Self { engine, module })
    }

    pub fn instantiate(self) -> Result<Wasmi031Runner, String> {
        let mut store = wasmi_031::Store::new(&self.engine, ());
        let linker = wasmi_031::Linker::<()>::new(&self.engine);
        let instance = linker
            .instantiate(&mut store, &self.module)
            .map_err(|e| format!("wasmi-0.31 instantiate failed: {e}"))?
            .start(&mut store)
            .map_err(|e| format!("wasmi-0.31 start failed: {e}"))?;
        let memory = instance
            .get_memory(&store, "memory")
            .ok_or("wasmi-0.31 missing memory export")?;
        let alloc_fn = instance
            .get_typed_func::<i32, i32>(&store, "cipher_alloc")
            .map_err(|e| format!("wasmi-0.31 missing cipher_alloc: {e}"))?;
        let dealloc_fn = instance
            .get_typed_func::<(i32, i32), ()>(&store, "cipher_dealloc")
            .map_err(|e| format!("wasmi-0.31 missing cipher_dealloc: {e}"))?;
        let init_fn = instance
            .get_typed_func::<(i32, i32), i32>(&store, "cipher_init")
            .map_err(|e| format!("wasmi-0.31 missing cipher_init: {e}"))?;
        let decrypt_fn = instance
            .get_typed_func::<(i32, i64, i32, i32), i32>(&store, "cipher_decrypt")
            .map_err(|e| format!("wasmi-0.31 missing cipher_decrypt: {e}"))?;
        let free_fn = instance
            .get_typed_func::<i32, ()>(&store, "cipher_free")
            .map_err(|e| format!("wasmi-0.31 missing cipher_free: {e}"))?;
        Ok(Wasmi031Runner {
            _engine: self.engine,
            _module: self.module,
            store,
            memory,
            alloc_fn,
            dealloc_fn,
            init_fn,
            decrypt_fn,
            free_fn,
            scratch_ptr: 0,
            scratch_size: 0,
        })
    }
}

impl Wasmi031Runner {
    fn ensure_scratch(&mut self, required: usize) -> Result<i32, String> {
        if required <= self.scratch_size && self.scratch_ptr != 0 {
            return Ok(self.scratch_ptr);
        }
        if self.scratch_ptr != 0 && self.scratch_size > 0 {
            let _ = self
                .dealloc_fn
                .call(&mut self.store, (self.scratch_ptr, self.scratch_size as i32));
            self.scratch_ptr = 0;
            self.scratch_size = 0;
        }
        let next = required.max(MIN_SCRATCH_SIZE);
        let ptr = self
            .alloc_fn
            .call(&mut self.store, next as i32)
            .map_err(|e| format!("wasmi-0.31 cipher_alloc failed: {e}"))?;
        if ptr <= 0 {
            return Err(format!("wasmi-0.31 cipher_alloc({next}) returned {ptr}"));
        }
        self.scratch_ptr = ptr;
        self.scratch_size = next;
        Ok(ptr)
    }
}

impl CipherEngine for Wasmi031Runner {
    fn init(&mut self, license: &[u8]) -> Result<i32, String> {
        let ptr = self.ensure_scratch(license.len())?;
        self.memory
            .write(&mut self.store, ptr as usize, license)
            .map_err(|e| format!("wasmi-0.31 memory write failed: {e}"))?;
        let handle = self
            .init_fn
            .call(&mut self.store, (ptr, license.len() as i32))
            .map_err(|e| format!("wasmi-0.31 cipher_init trap: {e}"))?;
        if handle <= 0 {
            return Err(format!("wasmi-0.31 cipher_init returned {handle}"));
        }
        Ok(handle)
    }

    fn decrypt(&mut self, handle: i32, offset: i64, buf: &mut [u8]) -> Result<(), String> {
        if buf.is_empty() {
            return Ok(());
        }
        let ptr = self.ensure_scratch(buf.len())?;
        self.memory
            .write(&mut self.store, ptr as usize, buf)
            .map_err(|e| format!("wasmi-0.31 memory write failed: {e}"))?;
        let status = self
            .decrypt_fn
            .call(&mut self.store, (handle, offset, ptr, buf.len() as i32))
            .map_err(|e| format!("wasmi-0.31 cipher_decrypt trap: {e}"))?;
        if status != 0 {
            return Err(format!("wasmi-0.31 cipher_decrypt returned {status}"));
        }
        self.memory
            .read(&self.store, ptr as usize, buf)
            .map_err(|e| format!("wasmi-0.31 memory read failed: {e}"))?;
        Ok(())
    }

    fn free(&mut self, handle: i32) -> Result<(), String> {
        self.free_fn
            .call(&mut self.store, handle)
            .map_err(|e| format!("wasmi-0.31 cipher_free trap: {e}"))
    }
}

impl Drop for Wasmi031Runner {
    fn drop(&mut self) {
        if self.scratch_ptr != 0 && self.scratch_size > 0 {
            let _ = self
                .dealloc_fn
                .call(&mut self.store, (self.scratch_ptr, self.scratch_size as i32));
        }
    }
}

// ---------- wasmi 2.0 ----------

pub struct Wasmi2Compiled {
    engine: wasmi_2::Engine,
    module: wasmi_2::Module,
}

pub struct Wasmi2Runner {
    _engine: wasmi_2::Engine,
    _module: wasmi_2::Module,
    store: wasmi_2::Store<()>,
    memory: wasmi_2::Memory,
    alloc_fn: wasmi_2::TypedFunc<i32, i32>,
    dealloc_fn: wasmi_2::TypedFunc<(i32, i32), ()>,
    init_fn: wasmi_2::TypedFunc<(i32, i32), i32>,
    decrypt_fn: wasmi_2::TypedFunc<(i32, i64, i32, i32), i32>,
    free_fn: wasmi_2::TypedFunc<i32, ()>,
    scratch_ptr: i32,
    scratch_size: usize,
}

impl Wasmi2Compiled {
    pub fn compile(wasm_bytes: &[u8]) -> Result<Self, String> {
        let engine = wasmi_2::Engine::default();
        let module = wasmi_2::Module::new(&engine, wasm_bytes)
            .map_err(|e| format!("wasmi-2 compile failed: {e}"))?;
        Ok(Self { engine, module })
    }

    pub fn instantiate(self) -> Result<Wasmi2Runner, String> {
        let mut store = wasmi_2::Store::new(&self.engine, ());
        let linker = wasmi_2::Linker::<()>::new(&self.engine);
        let instance = linker
            .instantiate_and_start(&mut store, &self.module)
            .map_err(|e| format!("wasmi-2 instantiate_and_start failed: {e}"))?;
        let memory = instance
            .get_memory(&store, "memory")
            .ok_or("wasmi-2 missing memory export")?;
        let alloc_fn = instance
            .get_typed_func::<i32, i32>(&store, "cipher_alloc")
            .map_err(|e| format!("wasmi-2 missing cipher_alloc: {e}"))?;
        let dealloc_fn = instance
            .get_typed_func::<(i32, i32), ()>(&store, "cipher_dealloc")
            .map_err(|e| format!("wasmi-2 missing cipher_dealloc: {e}"))?;
        let init_fn = instance
            .get_typed_func::<(i32, i32), i32>(&store, "cipher_init")
            .map_err(|e| format!("wasmi-2 missing cipher_init: {e}"))?;
        let decrypt_fn = instance
            .get_typed_func::<(i32, i64, i32, i32), i32>(&store, "cipher_decrypt")
            .map_err(|e| format!("wasmi-2 missing cipher_decrypt: {e}"))?;
        let free_fn = instance
            .get_typed_func::<i32, ()>(&store, "cipher_free")
            .map_err(|e| format!("wasmi-2 missing cipher_free: {e}"))?;
        Ok(Wasmi2Runner {
            _engine: self.engine,
            _module: self.module,
            store,
            memory,
            alloc_fn,
            dealloc_fn,
            init_fn,
            decrypt_fn,
            free_fn,
            scratch_ptr: 0,
            scratch_size: 0,
        })
    }
}

impl Wasmi2Runner {
    fn ensure_scratch(&mut self, required: usize) -> Result<i32, String> {
        if required <= self.scratch_size && self.scratch_ptr != 0 {
            return Ok(self.scratch_ptr);
        }
        if self.scratch_ptr != 0 && self.scratch_size > 0 {
            let _ = self
                .dealloc_fn
                .call(&mut self.store, (self.scratch_ptr, self.scratch_size as i32));
            self.scratch_ptr = 0;
            self.scratch_size = 0;
        }
        let next = required.max(MIN_SCRATCH_SIZE);
        let ptr = self
            .alloc_fn
            .call(&mut self.store, next as i32)
            .map_err(|e| format!("wasmi-2 cipher_alloc failed: {e}"))?;
        if ptr <= 0 {
            return Err(format!("wasmi-2 cipher_alloc({next}) returned {ptr}"));
        }
        self.scratch_ptr = ptr;
        self.scratch_size = next;
        Ok(ptr)
    }
}

impl CipherEngine for Wasmi2Runner {
    fn init(&mut self, license: &[u8]) -> Result<i32, String> {
        let ptr = self.ensure_scratch(license.len())?;
        self.memory
            .write(&mut self.store, ptr as usize, license)
            .map_err(|e| format!("wasmi-2 memory write failed: {e}"))?;
        let handle = self
            .init_fn
            .call(&mut self.store, (ptr, license.len() as i32))
            .map_err(|e| format!("wasmi-2 cipher_init trap: {e}"))?;
        if handle <= 0 {
            return Err(format!("wasmi-2 cipher_init returned {handle}"));
        }
        Ok(handle)
    }

    fn decrypt(&mut self, handle: i32, offset: i64, buf: &mut [u8]) -> Result<(), String> {
        if buf.is_empty() {
            return Ok(());
        }
        let ptr = self.ensure_scratch(buf.len())?;
        self.memory
            .write(&mut self.store, ptr as usize, buf)
            .map_err(|e| format!("wasmi-2 memory write failed: {e}"))?;
        let status = self
            .decrypt_fn
            .call(&mut self.store, (handle, offset, ptr, buf.len() as i32))
            .map_err(|e| format!("wasmi-2 cipher_decrypt trap: {e}"))?;
        if status != 0 {
            return Err(format!("wasmi-2 cipher_decrypt returned {status}"));
        }
        self.memory
            .read(&self.store, ptr as usize, buf)
            .map_err(|e| format!("wasmi-2 memory read failed: {e}"))?;
        Ok(())
    }

    fn free(&mut self, handle: i32) -> Result<(), String> {
        self.free_fn
            .call(&mut self.store, handle)
            .map_err(|e| format!("wasmi-2 cipher_free trap: {e}"))
    }
}

impl Drop for Wasmi2Runner {
    fn drop(&mut self) {
        if self.scratch_ptr != 0 && self.scratch_size > 0 {
            let _ = self
                .dealloc_fn
                .call(&mut self.store, (self.scratch_ptr, self.scratch_size as i32));
        }
    }
}

// ---------- native (playplay_wasm directly) ----------

pub struct NativeRunner;

impl CipherEngine for NativeRunner {
    fn init(&mut self, license: &[u8]) -> Result<i32, String> {
        let handle = playplay_wasm::cipher_init(license.as_ptr(), license.len());
        if handle <= 0 {
            return Err(format!("native cipher_init returned {handle}"));
        }
        Ok(handle)
    }

    fn decrypt(&mut self, handle: i32, offset: i64, buf: &mut [u8]) -> Result<(), String> {
        if buf.is_empty() {
            return Ok(());
        }
        let status = playplay_wasm::cipher_decrypt(handle, offset, buf.as_mut_ptr(), buf.len());
        if status != 0 {
            return Err(format!("native cipher_decrypt returned {status}"));
        }
        Ok(())
    }

    fn free(&mut self, handle: i32) -> Result<(), String> {
        playplay_wasm::cipher_free(handle);
        Ok(())
    }
}

// ---------- benchmark harness ----------

#[derive(Debug, Clone)]
pub struct BenchReport {
    pub engine: String,
    pub total_bytes: usize,
    pub chunk_size: usize,
    pub compile_ms: f64,
    pub instantiate_ms: f64,
    pub cold_init_ms: f64,
    pub warm_init_ms: f64,
    pub decrypt_ms: f64,
    pub throughput_mb_s: f64,
    pub seek_avg_ms: f64,
    pub mem_baseline: MemorySnapshot,
    pub mem_after_compile: MemorySnapshot,
    pub mem_after_instantiate: MemorySnapshot,
    pub mem_after_cold_init: MemorySnapshot,
    pub mem_after_decrypt: MemorySnapshot,
    pub mem_after_drop: MemorySnapshot,
    pub mem_peak_rss_bytes: u64,
}

impl BenchReport {
    pub fn to_kv_line(&self) -> String {
        format!(
            "engine={} total_bytes={} chunk_size={} compile_ms={:.3} instantiate_ms={:.3} cold_init_ms={:.3} warm_init_ms={:.3} decrypt_ms={:.3} throughput_mb_s={:.3} seek_avg_ms={:.3} base_rss={} base_priv={} comp_rss={} comp_priv={} inst_rss={} inst_priv={} cold_rss={} cold_priv={} dec_rss={} dec_priv={} drop_rss={} drop_priv={} peak_rss={}",
            self.engine,
            self.total_bytes,
            self.chunk_size,
            self.compile_ms,
            self.instantiate_ms,
            self.cold_init_ms,
            self.warm_init_ms,
            self.decrypt_ms,
            self.throughput_mb_s,
            self.seek_avg_ms,
            self.mem_baseline.working_set_bytes,
            self.mem_baseline.private_bytes,
            self.mem_after_compile.working_set_bytes,
            self.mem_after_compile.private_bytes,
            self.mem_after_instantiate.working_set_bytes,
            self.mem_after_instantiate.private_bytes,
            self.mem_after_cold_init.working_set_bytes,
            self.mem_after_cold_init.private_bytes,
            self.mem_after_decrypt.working_set_bytes,
            self.mem_after_decrypt.private_bytes,
            self.mem_after_drop.working_set_bytes,
            self.mem_after_drop.private_bytes,
            self.mem_peak_rss_bytes,
        )
    }

    pub fn from_kv_line(line: &str) -> Result<Self, String> {
        let mut map = std::collections::HashMap::new();
        for tok in line.split_whitespace() {
            if let Some((k, v)) = tok.split_once('=') {
                map.insert(k, v);
            }
        }
        let get_str = |k: &str| {
            map.get(k)
                .copied()
                .ok_or_else(|| format!("missing key {k} in report line: {line}"))
        };
        let get_f64 = |k: &str| -> Result<f64, String> {
            get_str(k)?
                .parse::<f64>()
                .map_err(|e| format!("bad f64 for {k}: {e}"))
        };
        let get_u64 = |k: &str| -> Result<u64, String> {
            get_str(k)?
                .parse::<u64>()
                .map_err(|e| format!("bad u64 for {k}: {e}"))
        };
        let get_usize = |k: &str| -> Result<usize, String> {
            get_str(k)?
                .parse::<usize>()
                .map_err(|e| format!("bad usize for {k}: {e}"))
        };
        let peak_rss = get_u64("peak_rss")?;
        Ok(Self {
            engine: get_str("engine")?.to_string(),
            total_bytes: get_usize("total_bytes")?,
            chunk_size: get_usize("chunk_size")?,
            compile_ms: get_f64("compile_ms")?,
            instantiate_ms: get_f64("instantiate_ms")?,
            cold_init_ms: get_f64("cold_init_ms")?,
            warm_init_ms: get_f64("warm_init_ms")?,
            decrypt_ms: get_f64("decrypt_ms")?,
            throughput_mb_s: get_f64("throughput_mb_s")?,
            seek_avg_ms: get_f64("seek_avg_ms")?,
            mem_baseline: MemorySnapshot {
                working_set_bytes: get_u64("base_rss")?,
                peak_working_set_bytes: 0,
                private_bytes: get_u64("base_priv")?,
            },
            mem_after_compile: MemorySnapshot {
                working_set_bytes: get_u64("comp_rss")?,
                peak_working_set_bytes: 0,
                private_bytes: get_u64("comp_priv")?,
            },
            mem_after_instantiate: MemorySnapshot {
                working_set_bytes: get_u64("inst_rss")?,
                peak_working_set_bytes: 0,
                private_bytes: get_u64("inst_priv")?,
            },
            mem_after_cold_init: MemorySnapshot {
                working_set_bytes: get_u64("cold_rss")?,
                peak_working_set_bytes: 0,
                private_bytes: get_u64("cold_priv")?,
            },
            mem_after_decrypt: MemorySnapshot {
                working_set_bytes: get_u64("dec_rss")?,
                peak_working_set_bytes: 0,
                private_bytes: get_u64("dec_priv")?,
            },
            mem_after_drop: MemorySnapshot {
                working_set_bytes: get_u64("drop_rss")?,
                peak_working_set_bytes: peak_rss,
                private_bytes: get_u64("drop_priv")?,
            },
            mem_peak_rss_bytes: peak_rss,
        })
    }
}

fn measure_cipher_phases<E: CipherEngine>(
    mut runner: E,
    engine_name: &str,
    total_bytes: usize,
    chunk_size: usize,
    compile_ms: f64,
    instantiate_ms: f64,
    mem_baseline: MemorySnapshot,
    mem_after_compile: MemorySnapshot,
    mem_after_instantiate: MemorySnapshot,
) -> Result<BenchReport, String> {
    let license_1 = decode_hex(REF_LICENSE_1_HEX);
    let license_2 = decode_hex(REF_LICENSE_2_HEX);
    let expected = decode_hex(REF_OUTPUT_HEX);

    // Phase 4: Cold init (decompresses ~13 MB P-code tables + derives first key)
    let t0 = Instant::now();
    let h1 = runner.init(&license_1)?;
    let cold_init_ms = t0.elapsed().as_secs_f64() * 1000.0;
    let mem_after_cold_init = sample_memory();

    // Verify exact PlayPlay reference vector on handle 1 before timing stream.
    let mut ref_buf: Vec<u8> = (0..64).map(|i| (i * 3) as u8).collect();
    runner.decrypt(h1, 0, &mut ref_buf)?;
    if ref_buf != expected {
        return Err(format!("{engine_name}: reference vector mismatch!"));
    }

    // Phase 5: Warm init (subsequent track key derivation with tables warm)
    let t1 = Instant::now();
    let h2 = runner.init(&license_2)?;
    let warm_init_ms = t1.elapsed().as_secs_f64() * 1000.0;

    // Phase 6: Sequential streaming decrypt
    let mut chunk = vec![0u8; chunk_size.max(16)];
    let mut offset = 0usize;
    let t2 = Instant::now();
    while offset < total_bytes {
        let len = (total_bytes - offset).min(chunk.len());
        let slice = &mut chunk[..len];
        for (i, b) in slice.iter_mut().enumerate() {
            *b = ((offset + i) * 31 + 7) as u8;
        }
        runner.decrypt(h1, offset as i64, slice)?;
        std::hint::black_box(&*slice);
        offset += len;
    }
    let decrypt_ms = t2.elapsed().as_secs_f64() * 1000.0;
    let throughput_mb_s = (total_bytes as f64 / (1024.0 * 1024.0)) / (decrypt_ms / 1000.0);
    let mem_after_decrypt = sample_memory();

    // Phase 7: Random-access seeks (16-byte aligned offsets, 64 KiB each)
    let seek_len = chunk_size.min(total_bytes.max(16));
    let mut seek_buf = vec![0u8; seek_len];
    let max_blocks = (total_bytes.saturating_sub(seek_len)) / 16;
    let t3 = Instant::now();
    for i in 0..SEEK_COUNT {
        let block = if max_blocks == 0 {
            0
        } else {
            ((i * 7919 + 13) % (max_blocks + 1)) * 16
        };
        for (j, b) in seek_buf.iter_mut().enumerate() {
            *b = ((block + j) * 17 + 3) as u8;
        }
        runner.decrypt(h1, block as i64, &mut seek_buf)?;
        std::hint::black_box(&seek_buf);
    }
    let seek_avg_ms = (t3.elapsed().as_secs_f64() * 1000.0) / SEEK_COUNT as f64;

    // Phase 8: Free handles and drop engine completely
    runner.free(h2)?;
    runner.free(h1)?;
    drop(runner);
    let mem_after_drop = sample_memory();

    let peak_rss = [
        mem_baseline.peak_working_set_bytes,
        mem_after_compile.peak_working_set_bytes,
        mem_after_instantiate.peak_working_set_bytes,
        mem_after_cold_init.peak_working_set_bytes,
        mem_after_decrypt.peak_working_set_bytes,
        mem_after_drop.peak_working_set_bytes,
    ]
    .into_iter()
    .max()
    .unwrap_or(0);

    Ok(BenchReport {
        engine: engine_name.to_string(),
        total_bytes,
        chunk_size,
        compile_ms,
        instantiate_ms,
        cold_init_ms,
        warm_init_ms,
        decrypt_ms,
        throughput_mb_s,
        seek_avg_ms,
        mem_baseline,
        mem_after_compile,
        mem_after_instantiate,
        mem_after_cold_init,
        mem_after_decrypt,
        mem_after_drop,
        mem_peak_rss_bytes: peak_rss,
    })
}

pub fn run_engine_benchmark(
    engine_name: &str,
    wasm_path: &Path,
    total_bytes: usize,
    chunk_size: usize,
) -> Result<BenchReport, String> {
    let mem_baseline = sample_memory();

    match engine_name {
        "wasmtime-14" => {
            let wasm_bytes = fs::read(wasm_path)
                .map_err(|e| format!("failed to read {}: {e}", wasm_path.display()))?;
            let t0 = Instant::now();
            let compiled = Wasmtime14Compiled::compile(&wasm_bytes)?;
            let compile_ms = t0.elapsed().as_secs_f64() * 1000.0;
            drop(wasm_bytes);
            let mem_after_compile = sample_memory();

            let t1 = Instant::now();
            let runner = compiled.instantiate()?;
            let instantiate_ms = t1.elapsed().as_secs_f64() * 1000.0;
            let mem_after_instantiate = sample_memory();

            measure_cipher_phases(
                runner,
                engine_name,
                total_bytes,
                chunk_size,
                compile_ms,
                instantiate_ms,
                mem_baseline,
                mem_after_compile,
                mem_after_instantiate,
            )
        }
        "wasmi-0.31" => {
            let wasm_bytes = fs::read(wasm_path)
                .map_err(|e| format!("failed to read {}: {e}", wasm_path.display()))?;
            let t0 = Instant::now();
            let compiled = Wasmi031Compiled::compile(&wasm_bytes)?;
            let compile_ms = t0.elapsed().as_secs_f64() * 1000.0;
            drop(wasm_bytes);
            let mem_after_compile = sample_memory();

            let t1 = Instant::now();
            let runner = compiled.instantiate()?;
            let instantiate_ms = t1.elapsed().as_secs_f64() * 1000.0;
            let mem_after_instantiate = sample_memory();

            measure_cipher_phases(
                runner,
                engine_name,
                total_bytes,
                chunk_size,
                compile_ms,
                instantiate_ms,
                mem_baseline,
                mem_after_compile,
                mem_after_instantiate,
            )
        }
        "wasmi-2" => {
            let wasm_bytes = fs::read(wasm_path)
                .map_err(|e| format!("failed to read {}: {e}", wasm_path.display()))?;
            let t0 = Instant::now();
            let compiled = Wasmi2Compiled::compile(&wasm_bytes)?;
            let compile_ms = t0.elapsed().as_secs_f64() * 1000.0;
            drop(wasm_bytes);
            let mem_after_compile = sample_memory();

            let t1 = Instant::now();
            let runner = compiled.instantiate()?;
            let instantiate_ms = t1.elapsed().as_secs_f64() * 1000.0;
            let mem_after_instantiate = sample_memory();

            measure_cipher_phases(
                runner,
                engine_name,
                total_bytes,
                chunk_size,
                compile_ms,
                instantiate_ms,
                mem_baseline,
                mem_after_compile,
                mem_after_instantiate,
            )
        }
        "native" => {
            let mem_after_compile = mem_baseline;
            let mem_after_instantiate = mem_baseline;
            measure_cipher_phases(
                NativeRunner,
                engine_name,
                total_bytes,
                chunk_size,
                0.0,
                0.0,
                mem_baseline,
                mem_after_compile,
                mem_after_instantiate,
            )
        }
        other => Err(format!(
            "unknown engine '{other}' (expected wasmtime-14, wasmi-0.31, wasmi-2, or native)"
        )),
    }
}
