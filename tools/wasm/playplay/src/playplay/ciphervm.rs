//! Reduced register-machine cipher VMs and extended state transform
//! (port of SpotiRip-Lossless `ciphervm.go` and `ciphervm_transform.go`,
//! derived from Spotify 1.3.12.2781).

use super::pcode::FxBuildHasher;
use flate2::read::GzDecoder;
use std::cell::Cell;
use std::collections::HashMap;
use std::io::Read;
use std::sync::{Mutex, OnceLock};

const VM_TLB_SIZE: usize = 16;
const VM_TLB_MASK: usize = VM_TLB_SIZE - 1;
const VM_MAX_RECYCLED_PAGES: usize = 64;
static VM_ZERO_PAGE: [u8; 4096] = [0u8; 4096];

const INIT_PROGRAM_GZ: &[u8] = include_bytes!("data/ciphervm-init-program.bin.gz");
const INIT_IMAGE_GZ: &[u8] = include_bytes!("data/ciphervm-init-image.bin.gz");
const SEEK_PROGRAM_GZ: &[u8] = include_bytes!("data/ciphervm-seek-program.bin.gz");
const SEEK_IMAGE_GZ: &[u8] = include_bytes!("data/ciphervm-seek-image.bin.gz");
const TRANSFORM_GZ: &[u8] = include_bytes!("data/ciphervm-transform.bin.gz");

const VM_ARENA_BASE: u64 = 0x4000_1000;
const VM_KEY_OFFSET: u64 = 0x104fc;
const VM_STATE_SIZE: usize = 744;
const VM_SCRAMBLE_ADD: u64 = 0xfb4;
const VM_SCRAMBLE_XOR: u64 = 0xf72;
const VM_SCRAMBLE_MUL: u64 = 0x1d9;
const VM_SCRAMBLE_MASK: u64 = 0xfff;

struct VmModel {
    kind: u8,
    access: u8,
    shift: u8,
    scale: u8,
    size: u8,
    target: u64,
    src_a: u64,
    src_b: u64,
    table: u64,
    table2: u64,
    source: u64,
    coefficient: u64,
    constant: u64,
}

struct VmStep {
    kind: u8,
    handler: u8,
    operand_length: u8,
    size: u8,
    base_index: u32,
    c8_index: u32,
    c10_index: u32,
    c18_index: u32,
    operand_offset: u32,
    model_index: u32,
    address: u64,
    value: u64,
    length: u32,
}

struct VmProgram {
    steps: Vec<VmStep>,
    bases: Vec<u64>,
    c8s: Vec<u64>,
    c10s: Vec<u32>,
    c18s: Vec<u64>,
    models: Vec<VmModel>,
    operands: Vec<u8>,
    input_address: u64,
    second_address: u64,
    output_address: u64,
    #[allow(dead_code)]
    output_size: u32,
    #[allow(dead_code)]
    input_kind: u32,
}

struct VmScratch {
    dirty: HashMap<u64, Box<[u8; 4096]>, FxBuildHasher>,
    free_pages: Vec<Box<[u8; 4096]>>,
    copy_buf: Vec<u8>,
}

impl VmScratch {
    fn new() -> Self {
        Self {
            dirty: HashMap::with_hasher(FxBuildHasher),
            free_pages: Vec::new(),
            copy_buf: Vec::new(),
        }
    }

    fn recycle(&mut self) {
        for (_, page) in self.dirty.drain() {
            if self.free_pages.len() < VM_MAX_RECYCLED_PAGES {
                self.free_pages.push(page);
            }
        }
    }
}

fn vm_scratch() -> &'static Mutex<VmScratch> {
    static SCRATCH: OnceLock<Mutex<VmScratch>> = OnceLock::new();
    SCRATCH.get_or_init(|| Mutex::new(VmScratch::new()))
}

struct VmMemory<'a, 's> {
    base: &'a HashMap<u64, Box<[u8; 4096]>, FxBuildHasher>,
    dirty: &'s mut HashMap<u64, Box<[u8; 4096]>, FxBuildHasher>,
    free_pages: &'s mut Vec<Box<[u8; 4096]>>,
    read_tlb: [Cell<(u64, *const u8)>; VM_TLB_SIZE],
    write_tlb: [(u64, *mut u8); VM_TLB_SIZE],
}

impl<'a, 's> VmMemory<'a, 's> {
    fn new(
        base: &'a HashMap<u64, Box<[u8; 4096]>, FxBuildHasher>,
        dirty: &'s mut HashMap<u64, Box<[u8; 4096]>, FxBuildHasher>,
        free_pages: &'s mut Vec<Box<[u8; 4096]>>,
    ) -> Self {
        dirty.clear();
        Self {
            base,
            dirty,
            free_pages,
            read_tlb: std::array::from_fn(|_| Cell::new((u64::MAX, std::ptr::null()))),
            write_tlb: [(u64::MAX, std::ptr::null_mut()); VM_TLB_SIZE],
        }
    }

    #[inline]
    fn resolve_read_page(&self, key: u64) -> *const u8 {
        let slot = (key as usize) & VM_TLB_MASK;
        let (cached_key, cached_ptr) = self.read_tlb[slot].get();
        if cached_key == key {
            return cached_ptr;
        }
        let ptr = if let Some(page) = self.dirty.get(&key) {
            page.as_ptr()
        } else if let Some(page) = self.base.get(&key) {
            page.as_ptr()
        } else {
            VM_ZERO_PAGE.as_ptr()
        };
        self.read_tlb[slot].set((key, ptr));
        ptr
    }

    #[inline]
    fn resolve_write_page(&mut self, key: u64) -> *mut u8 {
        let slot = (key as usize) & VM_TLB_MASK;
        let (cached_key, cached_ptr) = self.write_tlb[slot];
        if cached_key == key {
            return cached_ptr;
        }
        let base = self.base;
        let free_pages = &mut self.free_pages;
        let ptr = self
            .dirty
            .entry(key)
            .or_insert_with(|| {
                let mut page = free_pages
                    .pop()
                    .unwrap_or_else(|| Box::new([0u8; 4096]));
                if let Some(src) = base.get(&key) {
                    page.copy_from_slice(&src[..]);
                } else {
                    page.fill(0);
                }
                page
            })
            .as_mut_ptr();
        self.write_tlb[slot] = (key, ptr);
        self.read_tlb[slot].set((key, ptr as *const u8));
        ptr
    }

    #[inline]
    fn read_slice(&self, address: u64, dst: &mut [u8]) {
        let mut cur = address;
        let mut done = 0usize;
        while done < dst.len() {
            let off = (cur & 0xfff) as usize;
            let chunk = (4096 - off).min(dst.len() - done);
            let ptr = self.resolve_read_page(cur >> 12);
            unsafe {
                std::ptr::copy_nonoverlapping(ptr.add(off), dst.as_mut_ptr().add(done), chunk);
            }
            done += chunk;
            cur = cur.wrapping_add(chunk as u64);
        }
    }

    #[inline]
    fn write_slice(&mut self, address: u64, src: &[u8]) {
        let mut cur = address;
        let mut done = 0usize;
        while done < src.len() {
            let off = (cur & 0xfff) as usize;
            let chunk = (4096 - off).min(src.len() - done);
            let ptr = self.resolve_write_page(cur >> 12);
            unsafe {
                std::ptr::copy_nonoverlapping(src.as_ptr().add(done), ptr.add(off), chunk);
            }
            done += chunk;
            cur = cur.wrapping_add(chunk as u64);
        }
    }

    #[inline]
    fn fill_zero(&mut self, address: u64, len: usize) {
        let mut cur = address;
        let mut done = 0usize;
        while done < len {
            let off = (cur & 0xfff) as usize;
            let chunk = (4096 - off).min(len - done);
            let ptr = self.resolve_write_page(cur >> 12);
            unsafe {
                std::ptr::write_bytes(ptr.add(off), 0, chunk);
            }
            done += chunk;
            cur = cur.wrapping_add(chunk as u64);
        }
    }

    #[inline]
    fn read8(&self, address: u64) -> u8 {
        let key = address >> 12;
        let off = (address & 0xfff) as usize;
        let ptr = self.resolve_read_page(key);
        unsafe { *ptr.add(off) }
    }

    #[inline]
    fn write8(&mut self, address: u64, value: u8) {
        let key = address >> 12;
        let off = (address & 0xfff) as usize;
        let ptr = self.resolve_write_page(key);
        unsafe {
            *ptr.add(off) = value;
        }
    }

    #[inline]
    fn read(&self, address: u64, size: usize) -> u64 {
        let off = (address & 0xfff) as usize;
        if off + size <= 4096 {
            let ptr = self.resolve_read_page(address >> 12);
            let mut buf = [0u8; 8];
            unsafe {
                std::ptr::copy_nonoverlapping(ptr.add(off), buf.as_mut_ptr(), size);
            }
            return u64::from_le_bytes(buf);
        }
        let mut buf = [0u8; 8];
        self.read_slice(address, &mut buf[..size]);
        u64::from_le_bytes(buf)
    }

    #[inline]
    fn write(&mut self, address: u64, size: usize, value: u64) {
        let off = (address & 0xfff) as usize;
        let buf = value.to_le_bytes();
        if off + size <= 4096 {
            let ptr = self.resolve_write_page(address >> 12);
            unsafe {
                std::ptr::copy_nonoverlapping(buf.as_ptr(), ptr.add(off), size);
            }
            return;
        }
        self.write_slice(address, &buf[..size]);
    }
}

struct VmMachine<'a, 's, 'b> {
    memory: &'b mut VmMemory<'a, 's>,
    base: u64,
    c8: u64,
    c10: u32,
    c18: u64,
    operands: &'b [u8],
}

impl<'a, 's, 'b> VmMachine<'a, 's, 'b> {
    #[inline]
    fn cell(&self, index: i64) -> u64 {
        self.base.wrapping_add((index.wrapping_mul(4)) as u64)
    }

    #[inline]
    fn r32(&self, index: i64) -> u32 {
        self.memory.read(self.cell(index), 4) as u32
    }

    #[inline]
    fn w32(&mut self, index: i64, value: u32) {
        let cell = self.cell(index);
        self.memory.write(cell, 4, value as u64);
    }

    #[inline]
    fn r64(&self, index: i64) -> u64 {
        self.memory.read(self.cell(index), 8)
    }

    #[inline]
    fn w64(&mut self, index: i64, value: u64) {
        let cell = self.cell(index);
        self.memory.write(cell, 8, value);
    }

    #[inline]
    fn op(&self, offset: usize, size: usize) -> u64 {
        let mut value = 0u64;
        for i in 0..size {
            if offset + i < self.operands.len() {
                value |= (self.operands[offset + i] as u64) << (8 * i);
            }
        }
        value
    }

    #[inline]
    fn index(&self, offset: usize) -> i64 {
        let value = self.op(offset, 2);
        if value & 0x8000 != 0 {
            value as i64 - 0x10000
        } else {
            value as i64
        }
    }

    #[inline]
    fn execute(&mut self, handler: u8) {
        match handler {
            1 => {
                let idx = self.index(0);
                let val = self.op(2, 4) as u32;
                self.w32(idx, val);
            }
            2 => {
                let source = self.index(0);
                let target = self.index(2);
                let v = (self.op(4, 4) as u32)
                    .wrapping_mul(self.r32(source))
                    .wrapping_add(self.op(8, 4) as u32);
                self.w32(target, v);
            }
            3 => {
                let target = self.index(0);
                let source = self.index(2);
                let v = (self.op(4, 4) as u32)
                    .wrapping_mul(self.r32(source))
                    .wrapping_add(self.op(8, 4) as u32);
                self.w32(target, v);
            }
            4 => {
                let source = self.index(0);
                let target = self.index(2);
                let v = self
                    .op(4, 8)
                    .wrapping_mul(self.r64(source))
                    .wrapping_add(self.op(0xc, 8));
                self.w64(target, v);
            }
            5 => {
                let target = self.index(0);
                let source = self.index(2);
                let v = self
                    .op(4, 8)
                    .wrapping_mul(self.r64(source))
                    .wrapping_add(self.op(0xc, 8));
                self.w64(target, v);
            }
            6 => {
                let index = self.index(0);
                let address = self
                    .op(2, 4)
                    .wrapping_add(self.r32(index) as u64)
                    .wrapping_add(self.c8);
                let val = self.r32(index + 1) as u64;
                self.memory.write(address, 4, val);
            }
            7 => {
                let index = self.index(0);
                let address = self
                    .op(2, 4)
                    .wrapping_add(self.r32(index) as u64)
                    .wrapping_add(self.c8);
                let val = (self.r32(index + 1) as u64) & 0xffff;
                self.memory.write(address, 2, val);
            }
            8 => {
                let index = self.index(0);
                let address = self
                    .op(2, 4)
                    .wrapping_add(self.r32(index) as u64)
                    .wrapping_add(self.c8);
                let val = (self.r32(index + 1) as u64) & 0xff;
                self.memory.write(address, 1, val);
            }
            9 => {
                let idx = self.index(0);
                let v = (self.c10 as u64)
                    .wrapping_mul(self.op(2, 4))
                    .wrapping_add(self.op(6, 8));
                self.w64(idx, v);
            }
            10 => {
                let index = self.index(0);
                let offset = self.r32(index);
                self.w32(index, 0);
                let address = self
                    .op(2, 4)
                    .wrapping_add(offset as u64)
                    .wrapping_add(self.c8);
                let b = self.memory.read(address, 1);
                let cell = self.cell(index);
                self.memory.write(cell, 1, b);
            }
            11 => {
                let index = self.index(0);
                let v = if self.r32(index) == 0 { 1 } else { 0 };
                self.w32(index, v);
            }
            12 => {
                let index = self.index(0);
                let v = self.r32(index) as u64;
                self.w64(index, v);
            }
            13 => {
                let idx = self.index(0);
                let v = (self.op(2, 2) as u32)
                    .wrapping_mul(self.c10)
                    .wrapping_add(self.op(4, 4) as u32);
                self.w32(idx, v);
            }
            14 => {
                let index = self.index(0);
                let count = self.r32(index + 2) & 0xff;
                let v = self.r64(index) << (count & 63);
                self.w64(index, v);
            }
            15 => {
                let index = self.index(0);
                let count = self.r32(index + 2) & 0xff;
                let v = self.r64(index) >> (count & 63);
                self.w64(index, v);
            }
            16 => {
                let index = self.index(0);
                let count = self.r32(index + 2) & 0xff;
                let v = self.r64(index).rotate_left(count & 63);
                self.w64(index, v);
            }
            17 => {}
            18 => {
                let val = self.r32(self.index(0)) as u64;
                self.memory.write(self.c18, 4, val);
            }
            19 => {
                let idx = self.index(0);
                let val = self.memory.read(self.c18, 4) as u32;
                self.w32(idx, val);
            }
            20 => {
                let index = self.index(0);
                let count = self.r32(index + 1) & 0xff;
                let v = self.r32(index) >> (count & 31);
                self.w32(index, v);
            }
            21 => {
                let index = self.index(0);
                let count = self.r32(index + 1) & 0xff;
                let v = self.r32(index) << (count & 31);
                self.w32(index, v);
            }
            22 => {
                let index = self.index(0);
                let count = self.r32(index + 1) & 0xff;
                let v = self.r32(index).rotate_left(count & 31);
                self.w32(index, v);
            }
            23 => {
                let index = self.index(0);
                let v = if self.r64(index) != self.r64(index + 2) {
                    1
                } else {
                    0
                };
                self.w32(index, v);
            }
            24 => {
                let index = self.index(0);
                let v = self.r32(index) & self.r32(index + 1);
                self.w32(index, v);
            }
            25 => {
                let index = self.index(0);
                let v = if self.r32(index) != self.r32(index + 1) {
                    1
                } else {
                    0
                };
                self.w32(index, v);
            }
            26 => {
                let index = self.index(0);
                let v = if self.r32(index) > self.r32(index + 1) {
                    1
                } else {
                    0
                };
                self.w32(index, v);
            }
            27 => {
                let index = self.index(0);
                let v = if self.r32(index) < self.r32(index + 1) {
                    1
                } else {
                    0
                };
                self.w32(index, v);
            }
            28 => {
                let index = self.index(0);
                let v = self.r64(index).wrapping_mul(self.r64(index + 2));
                self.w64(index, v);
            }
            29 => {
                let index = self.index(0);
                let v = self.r32(index).wrapping_mul(self.r32(index + 1));
                self.w32(index, v);
            }
            30 => {
                let index = self.index(0);
                let v = self.r32(index).wrapping_add(self.r32(index + 1));
                self.w32(index, v);
            }
            31 => {
                let index = self.index(0);
                let v = self.r32(index).wrapping_sub(self.r32(index + 1));
                self.w32(index, v);
            }
            32 => {
                let index = self.index(0);
                let v = self.r32(index) ^ self.r32(index + 1);
                self.w32(index, v);
            }
            33 => {
                let index = self.index(0);
                let v = self.r32(index) | self.r32(index + 1);
                self.w32(index, v);
            }
            34 => {
                let index = self.index(0);
                let v = self.r64(index).wrapping_add(self.r64(index + 2));
                self.w64(index, v);
            }
            35 => {
                let index = self.index(0);
                let v = self.r64(index).wrapping_sub(self.r64(index + 2));
                self.w64(index, v);
            }
            36 => {
                let index = self.index(0);
                let v = self.r64(index) & self.r64(index + 2);
                self.w64(index, v);
            }
            37 => {
                let index = self.index(0);
                let v = self.r64(index) | self.r64(index + 2);
                self.w64(index, v);
            }
            38 => {
                let idx = self.index(0);
                let v = self.op(2, 8);
                self.w64(idx, v);
            }
            39 => {
                let index = self.index(0);
                let offset = self.r32(index);
                self.w32(index, 0);
                let address = self
                    .op(2, 4)
                    .wrapping_add(offset as u64)
                    .wrapping_add(self.c8);
                let v = self.memory.read(address, 4) as u32;
                self.w32(index, v);
            }
            40 => {
                let index = self.index(0);
                let address = self
                    .op(2, 4)
                    .wrapping_add(self.r32(index) as u64)
                    .wrapping_add(self.c8);
                let v = self.memory.read(address, 1);
                self.w64(index, v);
            }
            41 => {
                let index = self.index(0);
                let address = self
                    .op(2, 4)
                    .wrapping_add(self.r32(index) as u64)
                    .wrapping_add(self.c8);
                let v = self.memory.read(address, 8);
                self.w64(index, v);
            }
            42 => {
                let index = self.index(0);
                let dividend = self.r32(index) as i32;
                let divisor = self.r32(index + 1) as i32;
                if divisor == 0 {
                    self.w32(index, 0);
                } else {
                    self.w32(index, dividend.wrapping_rem(divisor) as u32);
                }
            }
            43 => {
                let index = self.index(0);
                let v = self.r32(index).rotate_left(self.c10 & 31);
                self.w32(index, v);
            }
            _ => {}
        }
    }
}

impl<'a, 's> VmMemory<'a, 's> {
    fn evaluate_model(&self, entry: &VmModel, key_pointer: u64) -> u64 {
        match entry.kind {
            1 => {
                let offset = entry
                    .target
                    .wrapping_sub(VM_ARENA_BASE)
                    .wrapping_sub(VM_KEY_OFFSET);
                self.read(key_pointer.wrapping_add(offset), entry.size as usize)
            }
            2 => {
                let a = self.read(entry.src_a, 4);
                let b = self.read(entry.src_b, 4);
                let address = entry
                    .table
                    .wrapping_add(a << (entry.shift & 63))
                    .wrapping_add(b.wrapping_mul(entry.scale as u64));
                if entry.access == 0 {
                    self.read(address, 1)
                } else {
                    self.read(address, 4)
                }
            }
            3 => {
                let a = self.read(entry.src_a, 4);
                let b = self.read(entry.src_b, 4);
                let t = b ^ self.read(entry.table.wrapping_add(a.wrapping_mul(4)), 4);
                let u = ((t.wrapping_add(VM_SCRAMBLE_ADD) & 0xffff_ffff) ^ VM_SCRAMBLE_XOR)
                    .wrapping_mul(VM_SCRAMBLE_MUL)
                    & VM_SCRAMBLE_MASK;
                t.wrapping_add(self.read(entry.table2.wrapping_add(u), 1)) & 0xff
            }
            4 => self.read(entry.source, entry.size as usize),
            5 => self
                .read(entry.source, 4)
                .wrapping_mul(entry.coefficient)
                .wrapping_add(entry.constant)
                & 0xffff_ffff,
            _ => 0,
        }
    }
}

fn decompress_gz(bytes: &[u8]) -> Result<Vec<u8>, String> {
    let mut decoder = GzDecoder::new(bytes);
    let mut out = Vec::new();
    decoder
        .read_to_end(&mut out)
        .map_err(|e| format!("cipher vm gzip: {e}"))?;
    Ok(out)
}

fn decode_image(data: &[u8]) -> Result<HashMap<u64, Box<[u8; 4096]>, FxBuildHasher>, String> {
    if data.len() < 10 || &data[..6] != b"SPCVI1" {
        return Err("cipher vm: invalid memory image".into());
    }
    let mut pages: HashMap<u64, Box<[u8; 4096]>, FxBuildHasher> =
        HashMap::with_hasher(FxBuildHasher);
    let count = u32::from_le_bytes(data[6..10].try_into().unwrap()) as usize;
    let mut offset = 10usize;
    for _ in 0..count {
        if offset + 12 > data.len() {
            return Err("cipher vm: truncated memory image".into());
        }
        let address = u64::from_le_bytes(data[offset..offset + 8].try_into().unwrap());
        let length = u32::from_le_bytes(data[offset + 8..offset + 12].try_into().unwrap()) as usize;
        offset += 12;
        if offset + length > data.len() {
            return Err("cipher vm: truncated memory run".into());
        }
        for pos in 0..length {
            let addr = address.wrapping_add(pos as u64);
            let page = pages
                .entry(addr >> 12)
                .or_insert_with(|| Box::new([0u8; 4096]));
            page[(addr & 0xfff) as usize] = data[offset + pos];
        }
        offset += length;
    }
    Ok(pages)
}

fn decode_program(data: &[u8]) -> Result<VmProgram, String> {
    if data.len() < 6 || &data[..6] != b"SPCVP1" {
        return Err("cipher vm: invalid program".into());
    }
    let mut offset = 6usize;
    let read_u32 = |off: &mut usize| -> Result<u32, String> {
        if *off + 4 > data.len() {
            return Err("cipher vm: truncated program".into());
        }
        let v = u32::from_le_bytes(data[*off..*off + 4].try_into().unwrap());
        *off += 4;
        Ok(v)
    };
    let read_u64 = |off: &mut usize| -> Result<u64, String> {
        if *off + 8 > data.len() {
            return Err("cipher vm: truncated program".into());
        }
        let v = u64::from_le_bytes(data[*off..*off + 8].try_into().unwrap());
        *off += 8;
        Ok(v)
    };
    let step_count = read_u32(&mut offset)? as usize;
    let base_count = read_u32(&mut offset)? as usize;
    let c8_count = read_u32(&mut offset)? as usize;
    let c10_count = read_u32(&mut offset)? as usize;
    let c18_count = read_u32(&mut offset)? as usize;
    let model_count = read_u32(&mut offset)? as usize;
    let operand_count = read_u32(&mut offset)? as usize;
    let input_kind = read_u32(&mut offset)?;
    let input_address = read_u64(&mut offset)?;
    let second_address = read_u64(&mut offset)?;
    let output_address = read_u64(&mut offset)?;
    let output_size = read_u32(&mut offset)?;

    let mut bases = Vec::with_capacity(base_count);
    for _ in 0..base_count {
        bases.push(read_u64(&mut offset)?);
    }
    let mut c8s = Vec::with_capacity(c8_count);
    for _ in 0..c8_count {
        c8s.push(read_u64(&mut offset)?);
    }
    let mut c10s = Vec::with_capacity(c10_count);
    for _ in 0..c10_count {
        c10s.push(read_u32(&mut offset)?);
    }
    let mut c18s = Vec::with_capacity(c18_count);
    for _ in 0..c18_count {
        c18s.push(read_u64(&mut offset)?);
    }
    let mut models = Vec::with_capacity(model_count);
    for _ in 0..model_count {
        if offset + 8 > data.len() {
            return Err("cipher vm: truncated models".into());
        }
        let kind = data[offset];
        let access = data[offset + 1];
        let shift = data[offset + 2];
        let scale = data[offset + 3];
        let size = data[offset + 4];
        offset += 8;
        let target = read_u64(&mut offset)?;
        let src_a = read_u64(&mut offset)?;
        let src_b = read_u64(&mut offset)?;
        let table = read_u64(&mut offset)?;
        let table2 = read_u64(&mut offset)?;
        let source = read_u64(&mut offset)?;
        let coefficient = read_u64(&mut offset)?;
        let constant = read_u64(&mut offset)?;
        models.push(VmModel {
            kind,
            access,
            shift,
            scale,
            size,
            target,
            src_a,
            src_b,
            table,
            table2,
            source,
            coefficient,
            constant,
        });
    }
    if offset + operand_count > data.len() {
        return Err("cipher vm: truncated operands".into());
    }
    let operands = data[offset..offset + operand_count].to_vec();
    offset += operand_count;

    let mut steps = Vec::with_capacity(step_count);
    for _ in 0..step_count {
        if offset >= data.len() {
            return Err("cipher vm: truncated program".into());
        }
        let kind = data[offset];
        offset += 1;
        let mut step = VmStep {
            kind,
            handler: 0,
            operand_length: 0,
            size: 0,
            base_index: 0,
            c8_index: 0,
            c10_index: 0,
            c18_index: 0,
            operand_offset: 0,
            model_index: 0,
            address: 0,
            value: 0,
            length: 0,
        };
        match kind {
            1 => {
                if offset + 2 > data.len() {
                    return Err("cipher vm: truncated program".into());
                }
                step.handler = u16::from_le_bytes(data[offset..offset + 2].try_into().unwrap()) as u8;
                offset += 2;
                step.base_index = read_u32(&mut offset)?;
                step.c8_index = read_u32(&mut offset)?;
                step.c10_index = read_u32(&mut offset)?;
                step.c18_index = read_u32(&mut offset)?;
                step.operand_offset = read_u32(&mut offset)?;
                if offset >= data.len() {
                    return Err("cipher vm: truncated program".into());
                }
                step.operand_length = data[offset];
                offset += 1;
            }
            2 => {
                step.address = read_u64(&mut offset)?;
                if offset >= data.len() {
                    return Err("cipher vm: truncated program".into());
                }
                step.size = data[offset];
                offset += 1;
                step.value = read_u64(&mut offset)?;
            }
            3 => {
                step.model_index = read_u32(&mut offset)?;
                step.address = read_u64(&mut offset)?;
                if offset >= data.len() {
                    return Err("cipher vm: truncated program".into());
                }
                step.size = data[offset];
                offset += 1;
            }
            4 => {
                step.address = read_u64(&mut offset)?;
                step.value = read_u64(&mut offset)?;
                step.length = read_u32(&mut offset)?;
            }
            5 => {
                step.address = read_u64(&mut offset)?;
                step.length = read_u32(&mut offset)?;
            }
            other => return Err(format!("cipher vm: unknown step {other}")),
        }
        steps.push(step);
    }

    Ok(VmProgram {
        steps,
        bases,
        c8s,
        c10s,
        c18s,
        models,
        operands,
        input_address,
        second_address,
        output_address,
        output_size,
        input_kind,
    })
}

impl VmProgram {
    fn run(&self, memory: &mut VmMemory<'_, '_>, copy_buf: &mut Vec<u8>, key_pointer: u64) {
        for step in &self.steps {
            match step.kind {
                1 => {
                    let start = step.operand_offset as usize;
                    let end = start + step.operand_length as usize;
                    let mut machine = VmMachine {
                        memory,
                        base: self.bases[step.base_index as usize],
                        c8: self.c8s[step.c8_index as usize],
                        c10: self.c10s[step.c10_index as usize],
                        c18: self.c18s[step.c18_index as usize],
                        operands: &self.operands[start..end],
                    };
                    machine.execute(step.handler);
                }
                2 => {
                    memory.write(step.address, step.size as usize, step.value);
                }
                3 => {
                    let entry = &self.models[step.model_index as usize];
                    let val = memory.evaluate_model(entry, key_pointer);
                    memory.write(step.address, step.size as usize, val);
                }
                4 => {
                    let len = step.length as usize;
                    copy_buf.resize(len, 0);
                    memory.read_slice(step.value, &mut copy_buf[..len]);
                    memory.write_slice(step.address, &copy_buf[..len]);
                }
                5 => {
                    memory.fill_zero(step.address, step.length as usize);
                }
                _ => {}
            }
        }
    }
}

struct CipherVm {
    program: VmProgram,
    base_pages: HashMap<u64, Box<[u8; 4096]>, FxBuildHasher>,
}

struct CipherTransform {
    add1: u32,
    xor1: u32,
    mul1: u32,
    mask1: u32,
    add2: u32,
    xor2: u32,
    mul2: u32,
    mask2: u32,
    #[allow(dead_code)]
    index: u8,
    state_offset: u8,
    tail_offset: u16,
    t1: u32,
    t2: Box<[u8; 1024]>,
    t3: u32,
    t4: Box<[u8; 4096]>,
}

fn load_cipher_vm(program_gz: &[u8], image_gz: &[u8]) -> Result<CipherVm, String> {
    let program_data = decompress_gz(program_gz)?;
    let image_data = decompress_gz(image_gz)?;
    let program = decode_program(&program_data)?;
    let base_pages = decode_image(&image_data)?;
    Ok(CipherVm {
        program,
        base_pages,
    })
}

fn init_vm() -> Result<&'static CipherVm, String> {
    static INIT_VM: OnceLock<Result<CipherVm, String>> = OnceLock::new();
    match INIT_VM.get_or_init(|| load_cipher_vm(INIT_PROGRAM_GZ, INIT_IMAGE_GZ)) {
        Ok(vm) => Ok(vm),
        Err(e) => Err(e.clone()),
    }
}

fn seek_vm() -> Result<&'static CipherVm, String> {
    static SEEK_VM: OnceLock<Result<CipherVm, String>> = OnceLock::new();
    match SEEK_VM.get_or_init(|| load_cipher_vm(SEEK_PROGRAM_GZ, SEEK_IMAGE_GZ)) {
        Ok(vm) => Ok(vm),
        Err(e) => Err(e.clone()),
    }
}

fn load_transform() -> Result<CipherTransform, String> {
    let data = decompress_gz(TRANSFORM_GZ)?;
    if data.len() < 6 || &data[..6] != b"SPCVT1" {
        return Err("cipher transform: invalid resource".into());
    }
    let mut offset = 6usize;
    let read_u32 = |off: &mut usize| -> Result<u32, String> {
        if *off + 4 > data.len() {
            return Err("cipher transform: truncated resource".into());
        }
        let v = u32::from_le_bytes(data[*off..*off + 4].try_into().unwrap());
        *off += 4;
        Ok(v)
    };
    let add1 = read_u32(&mut offset)?;
    let xor1 = read_u32(&mut offset)?;
    let mul1 = read_u32(&mut offset)?;
    let mask1 = read_u32(&mut offset)?;
    let add2 = read_u32(&mut offset)?;
    let xor2 = read_u32(&mut offset)?;
    let mul2 = read_u32(&mut offset)?;
    let mask2 = read_u32(&mut offset)?;
    if offset + 4 + 4 + 1024 + 4 + 4096 > data.len() {
        return Err("cipher transform: truncated resource".into());
    }
    let index = data[offset];
    let state_offset = data[offset + 1];
    offset += 2;
    let tail_offset = u16::from_le_bytes(data[offset..offset + 2].try_into().unwrap());
    offset += 2;
    let t1 = u32::from_le_bytes(data[offset..offset + 4].try_into().unwrap());
    offset += 4;
    let mut t2 = Box::new([0u8; 1024]);
    t2.copy_from_slice(&data[offset..offset + 1024]);
    offset += 1024;
    let t3 = u32::from_le_bytes(data[offset..offset + 4].try_into().unwrap());
    offset += 4;
    let mut t4 = Box::new([0u8; 4096]);
    t4.copy_from_slice(&data[offset..offset + 4096]);
    Ok(CipherTransform {
        add1,
        xor1,
        mul1,
        mask1,
        add2,
        xor2,
        mul2,
        mask2,
        index,
        state_offset,
        tail_offset,
        t1,
        t2,
        t3,
        t4,
    })
}

fn transform_data() -> Result<&'static CipherTransform, String> {
    static TRANSFORM: OnceLock<Result<CipherTransform, String>> = OnceLock::new();
    match TRANSFORM.get_or_init(load_transform) {
        Ok(t) => Ok(t),
        Err(e) => Err(e.clone()),
    }
}

/// Warm the reduced cipher VMs and extended transform tables.
pub(crate) fn preload() -> Result<(), String> {
    let _ = init_vm()?;
    let _ = seek_vm()?;
    let _ = transform_data()?;
    Ok(())
}

/// Derive the 744-byte cipher state from the 28-byte PlayPlay key.
pub(crate) fn derive_cipher_state(key: &[u8; 28]) -> Result<[u8; VM_STATE_SIZE], String> {
    let vm = init_vm()?;
    let mut scratch = vm_scratch().lock().unwrap_or_else(|e| e.into_inner());
    let VmScratch {
        dirty,
        free_pages,
        copy_buf,
    } = &mut *scratch;
    let mut state = [0u8; VM_STATE_SIZE];
    {
        let mut memory = VmMemory::new(&vm.base_pages, dirty, free_pages);
        memory.write_slice(vm.program.input_address, key);
        vm.program.run(&mut memory, copy_buf, vm.program.input_address);
        memory.read_slice(vm.program.output_address, &mut state);
    }
    scratch.recycle();
    Ok(state)
}

/// Advance the cipher state to the given 16-byte block index.
pub(crate) fn seek_cipher_state(
    state: &[u8; VM_STATE_SIZE],
    block: u64,
) -> Result<[u8; VM_STATE_SIZE], String> {
    if block > u32::MAX as u64 {
        return Err("PlayPlay block index is out of range".into());
    }
    let vm = seek_vm()?;
    let mut scratch = vm_scratch().lock().unwrap_or_else(|e| e.into_inner());
    let VmScratch {
        dirty,
        free_pages,
        copy_buf,
    } = &mut *scratch;
    let mut result = [0u8; VM_STATE_SIZE];
    {
        let mut memory = VmMemory::new(&vm.base_pages, dirty, free_pages);
        memory.write_slice(vm.program.input_address, state);
        memory.write(vm.program.second_address, 4, block);
        vm.program.run(&mut memory, copy_buf, vm.program.input_address);
        memory.read_slice(vm.program.output_address, &mut result);
    }
    scratch.recycle();
    Ok(result)
}

/// Apply the extended transformation of the cipher state at block-counter rollover.
pub(crate) fn transform_cipher_state(
    state: &[u8; VM_STATE_SIZE],
) -> Result<[u8; VM_STATE_SIZE], String> {
    let record = transform_data()?;
    let tail = state[record.tail_offset as usize] as u32;
    let first = (state[record.state_offset as usize] as u32) ^ record.t1;
    let index1 = (first.wrapping_add(record.add1) ^ record.xor1).wrapping_mul(record.mul1)
        & record.mask1;
    let mixed = first.wrapping_add(record.t2[index1 as usize] as u32) & 0xff;
    let combined = mixed ^ tail;
    let second = ((combined & 0xff).wrapping_add(1) & 0xff) ^ tail;
    let third = second ^ record.t3;
    let index2 = (third.wrapping_add(record.add2) ^ record.xor2).wrapping_mul(record.mul2)
        & record.mask2;
    let output = third.wrapping_add(record.t4[index2 as usize] as u32) & 0xff;
    let mut result = *state;
    result[record.state_offset as usize] = output as u8;
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(s: &str) -> Vec<u8> {
        let b = s.as_bytes();
        (0..b.len() / 2)
            .map(|i| u8::from_str_radix(std::str::from_utf8(&b[i * 2..i * 2 + 2]).unwrap(), 16).unwrap())
            .collect()
    }

    const CAPTURE_A_KEY: &str = "d74a83e26643beb52c187451ace8970429e84bca9793d80e01000000";
    const CAPTURE_A_STATE: &str = "065abca946c1e265af1249df5c95c59bd9fdbee972e1d364bbe7e3e11c88fb1cd1690db6ebe321e9c9b9099bc0fa3497131ca93e5288386f4143ed0f2f5e3dd083a9ad7e83d29d8ad11edaa8167b16415dc7bbe672332bf7f5740f0530b5b1cbc6764c7d88f562894db39ddf1b30dc085ae637d8d751592bc621a3c21500f1d9e83b6820f59ccf5d5d25adeb627d2bdeca523e8e9c1739c79c7304b13febf299171297a3390bd4ca195ced598665d263f61dbf58049ad393dc934451489ebe16fa209b6821653151bfb28f1523728bcd00f52a7184768ae1e1514607651cfad52c5412ba018f91e1c5bddedb4d2eeb877265473c13a7e20d2320509ffab535e63e897795a01eb308168defd1cabce8af739c7f39458b0bc85eccf7e4bbf56a6e868a7a49374a96b42dd4b7d07059d35f42d73a5dd2fc55a4045874e364909b338560c0619d36631b11cbb2b88cc9aaae6888ff84245c80a1b9c6a82bc10569d60f40d8da14bf250643f978f8924c9e1d001946fd186bf32a6c3f79b1b0f0edc402a9cfa6f126ee629a447c4f6db6d9ddea303d531a94df15071c21c398abe78e31f6e5a30edcfb675b29be0a387e096f836610a5414e277d1f2fa203cefe994b52c732287651f481e9c25a347b5617e0ad9371cdf2d5ec3b0c48ac7522829757f7f32348385dc5e6d4b4e106beb6579e63b7a17da6ec0546d2c0ccf08c6ca7a4d866a8ca7245a929245bbb686beb2b86ba8b37ff1c0c7c854132c8fe59f8c283bf622edbf127f62dc74d642c42364c07d3fab911fdc3d74449219c5102ddcf0e471f3c9a9261ceeebd4bad30ae3dc41ae07b7f5a403a0a706fe713deda17edc1df670b08aafb28e93ec610435073d0695874fc1e6eea65b326a5ef208a7a5f6a99e30480e2849f0d6da35cb13fb59b9316d939331282e4b8904a1bab0318968e2588f5bcaf75769dcdf994ac1d957e52d1cb54f2f4016079344f001581873bd62ab0c9a297914eb2e5982277785614192f55898ddc31350971a05e0f53d58fe86cf22ccb4ec0b43c";
    const CAPTURE_C_KEY: &str = "e6c42e052a2f88c57a75c0204b8a0b1f6dca2e9e31f5964f01000000";
    const CAPTURE_C_STATE: &str = "6498a8342951c6086232fe8e95c6c59b283fd154758ec89e609e2c74cdfb013c12104e89039c3be9a81b326941f75c06c1cc899404a4aa75451cc950b9a88277bf739b56084f01ea72d56bed003fd2e7f66d9d0d756de0955e789ff51512c2a79521d84881be82a438822ddb147e76e31423d900f7b16b3182d40e3328f2f15ffefa8b643f30abe90c5d15a5bd0ecfd0aa5a5735b72471dc237c6fdff7e77b046d1938d3091c1549dd8d76a6135bc346a8fa6254fd58dffec4a617f89a5f0991824a6385cda5549fbf7be76a7843b774cb9b54bcc8e18d2c8694bce76e98415e2c5412ba018f91e1c5bddedb4d2eeb877265473c13a7e20d2320509ffab535e63e897795a01eb308168defd1cabce8af739c7f39458b0bc85eccf7e4bbf56a6e868a7a49374a96b42dd4b7d07059d35f42d73a5dd2fc55a4045874e364909b338560c0619d36631b11cbb2b88cc9aaae6888ff84245c80a1b9c6a82bc10569d60f40d8da14bf250643f978f8924c9e1d001946fd186bf32a6c3f79b1b0f0edc402a9cfa6f126ee629a447c4f6db6d9ddea303d531a94df15071c21c398abe78e31f6e5a30edcfb675b29be0a387e096f836610a5414e277d1f2fa203cefe994b52c732287651f481e9c25a347b5617e0ad9371cdf2d5ec3b0c48ac7522829757f7f32348385dc5e6d4b4e106beb6579e63b7a17da6ec0546d2c0ccf08c6ca7a4d866a8ca7245a929245bbb686beb2b86ba8b37ff1c0c7c854132c8fe59f8c283bf622edbf127f62dc74d642c42364c07d3fab911fdc3d74449219c5102ddcf0e471f3c9a9261ceeebd4bad30ae3dc41ae07b7f5a403a0a706fe713deda17edc1df670b08aafb28e93ec610435073d0695874fc1e6eea65b326a5ef208a7a5f6a99e30480e2849f0d6da35cb13fb59b9316d939331282e4b8904a1bab0318968e2588f5bcaf75769dcdf994ac1d957e52d1cb54f2f4016079344f001581873bd62ab0c9a297914eb2e5982277785614192f55898ddc31350971a05e0f53d58fe86cf239fdefc0b483";

    #[test]
    fn derive_cipher_state_captures() {
        for (name, key_hex, state_hex) in [
            ("capture A", CAPTURE_A_KEY, CAPTURE_A_STATE),
            ("capture C", CAPTURE_C_KEY, CAPTURE_C_STATE),
        ] {
            let key: [u8; 28] = hex(key_hex).try_into().unwrap();
            let expected: [u8; VM_STATE_SIZE] = hex(state_hex).try_into().unwrap();
            let actual = derive_cipher_state(&key).unwrap();
            assert_eq!(actual, expected, "{name} state mismatch");
        }
    }

    #[test]
    fn transform_cipher_state_matches_reference() {
        let state: [u8; VM_STATE_SIZE] = hex(CAPTURE_A_STATE).try_into().unwrap();
        let transformed = transform_cipher_state(&state).unwrap();
        let mut changed = 0usize;
        for i in 0..VM_STATE_SIZE {
            if state[i] != transformed[i] {
                changed += 1;
                assert_eq!(i, 13, "unexpected change at offset {i}");
            }
        }
        assert_eq!(changed, 1);
        assert_eq!(transformed[13], 0x92);
    }

    #[test]
    fn seek_cipher_state_block_1() {
        let state: [u8; VM_STATE_SIZE] = hex(CAPTURE_A_STATE).try_into().unwrap();
        let seeked = seek_cipher_state(&state, 1).unwrap();
        let changed = (0..VM_STATE_SIZE)
            .filter(|&i| state[i] != seeked[i])
            .count();
        assert!(changed > 0 && changed <= 4, "unexpected changed bytes: {changed}");
    }
}
