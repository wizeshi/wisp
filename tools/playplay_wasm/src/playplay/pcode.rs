//! Clean-room P-code runtime for PlayPlay license key derivation.
//!
//! Resource format and response-chain runner ported from SpotiRip-Lossless
//! `internal/spotifyclean/native` (CC BY-NC-SA 4.0, Spotify 1.3.12.2781).

use flate2::read::GzDecoder;
use std::collections::HashMap;
use std::io::Read;
use std::sync::{Arc, OnceLock};

const K_IMAGE_HEAP: u64 = 0x4000_0000;
const K_HEAP_SIZE: u64 = 0x0100_0000;
const K_STUB: u64 = 0x5000_0000;
const K_STOP: u64 = 0x5010_0000;
const K_FIND_OBJECT: u64 = 0x5020_0000;
const K_DERIVE_ENTRY: u64 = 0x170_5140;
const K_RESULT: u64 = 0x16d_8841;
const K_MODULE_SIZE: u64 = 0x3da_9fc0;
const K_PAGE: u64 = 4096;
const K_INSTRUCTION_LIMIT: u64 = 200_000_000;
const K_CHAIN_ENTRY: u64 = 0x16d_7385;
const K_CHAIN_STACK: u64 = 0x7e00_0000_0000;
const K_CHAIN_THREAD: u64 = K_CHAIN_STACK + 0x3850;
const K_CHAIN_CONTEXT: u64 = 0x7f00_0000_0000;
const K_CHAIN_BUFFER: u64 = K_CHAIN_CONTEXT + 0x1000;
const K_CHAIN_BLOCK: u64 = K_CHAIN_CONTEXT + 0x2000;
const K_CHAIN_ARENA: u64 = 0x200_0000;

const ENTROPY: [u8; 24] = [
    0xb5, 0x6b, 0x01, 0xb4, 0xc0, 0x6c, 0x97, 0xbc, 0x6b, 0xc4, 0x31, 0x82, 0x72, 0xd3, 0xdc, 0x16,
    0x5a, 0xde, 0x5b, 0xad, 0x93, 0x8c, 0x19, 0x68,
];

const PROGRAM_GZ: &[u8] = include_bytes!("data/program.bin.gz");
const MEMORY_GZ: &[u8] = include_bytes!("data/initial-memory.bin.gz");
const IMPORTS_INC: &str = include_str!("data/imports.inc");

// Space values in SPCP1 varnodes.
const SPACE_NONE: u8 = 0;
const SPACE_CONSTANT: u8 = 1;
const SPACE_RAM: u8 = 2;
const SPACE_REG: u8 = 3;
const SPACE_UNIQUE: u8 = 4;

#[inline]
fn mask(size: u8) -> u128 {
    if size >= 16 {
        u128::MAX
    } else if size == 0 {
        0
    } else {
        (1u128 << (size as u32 * 8)) - 1
    }
}

#[inline]
fn signed_value(value: u128, size: u8) -> i128 {
    let mut v = value;
    if size < 16 && size > 0 && (v & (1u128 << (size as u32 * 8 - 1))) != 0 {
        v |= !mask(size);
    }
    v as i128
}

#[inline]
fn low(value: u128) -> u64 {
    value as u64
}

#[inline]
fn as_f64(value: u128, size: u8) -> f64 {
    if size == 8 {
        f64::from_bits(low(value))
    } else {
        f32::from_bits(low(value) as u32) as f64
    }
}

#[inline]
fn float_bits(value: f64, size: u8) -> u128 {
    if size == 8 {
        value.to_bits() as u128
    } else {
        (value as f32).to_bits() as u128
    }
}

#[inline]
fn is_nan32(bits: u32) -> bool {
    (bits & 0x7f80_0000) == 0x7f80_0000 && (bits & 0x007f_ffff) != 0
}

#[inline]
fn is_nan64(bits: u64) -> bool {
    (bits & 0x7ff0_0000_0000_0000) == 0x7ff0_0000_0000_0000
        && (bits & 0x000f_ffff_ffff_ffff) != 0
}

fn float_add_bits(a: u128, b: u128, size: u8) -> u128 {
    if size == 4 {
        let x = low(a) as u32;
        let y = low(b) as u32;
        if is_nan32(x) {
            return (x | 0x0040_0000) as u128;
        }
        if is_nan32(y) {
            return (y | 0x0040_0000) as u128;
        }
        return (f32::from_bits(x) + f32::from_bits(y)).to_bits() as u128;
    }
    let x = low(a);
    let y = low(b);
    if is_nan64(x) {
        return (x | 0x0008_0000_0000_0000) as u128;
    }
    if is_nan64(y) {
        return (y | 0x0008_0000_0000_0000) as u128;
    }
    (f64::from_bits(x) + f64::from_bits(y)).to_bits() as u128
}

fn float_sub_bits(a: u128, b: u128, size: u8) -> u128 {
    if size == 4 {
        let x = low(a) as u32;
        let y = low(b) as u32;
        if is_nan32(x) {
            return (x | 0x0040_0000) as u128;
        }
        if is_nan32(y) {
            return (y | 0x0040_0000) as u128;
        }
        return (f32::from_bits(x) - f32::from_bits(y)).to_bits() as u128;
    }
    let x = low(a);
    let y = low(b);
    if is_nan64(x) {
        return (x | 0x0008_0000_0000_0000) as u128;
    }
    if is_nan64(y) {
        return (y | 0x0008_0000_0000_0000) as u128;
    }
    (f64::from_bits(x) - f64::from_bits(y)).to_bits() as u128
}

fn float2float_bits(a: u128, from: u8, to: u8) -> u128 {
    if from == to {
        return a;
    }
    if from == 4 {
        let x = low(a) as u32;
        if is_nan32(x) {
            let sign = (x as u64) & 0x8000_0000;
            let mantissa = (x as u64) & 0x007f_ffff;
            return ((sign << 32) | 0x7ff0_0000_0000_0000 | ((mantissa | 0x0040_0000) << 29))
                as u128;
        }
        return (f32::from_bits(x) as f64).to_bits() as u128;
    }
    let x = low(a);
    if is_nan64(x) {
        let sign = x & 0x8000_0000_0000_0000;
        let mantissa = x & 0x000f_ffff_ffff_ffff;
        return ((sign >> 32)
            | 0x7f80_0000
            | (((mantissa | 0x0008_0000_0000_0000) >> 29) as u32 as u64)) as u128;
    }
    (f64::from_bits(x) as f32).to_bits() as u128
}

#[derive(Clone, Copy, Default)]
struct Varnode {
    space: u8,
    size: u8,
    offset: u64,
}

#[derive(Clone, Copy, Default)]
struct Operation {
    opcode: u8,
    output: Varnode,
    inputs: [Varnode; 3],
}

#[derive(Clone, Copy)]
struct Instruction {
    address: u64,
    ops_start: u32,
    ops_count: u16,
    size: u8,
}

struct PackedOperation {
    opcode: u8,
    nodes: [u16; 4],
}

struct Program {
    instructions: Vec<Instruction>,
    operations: Vec<PackedOperation>,
    // The bundled program repeats just 29,021 distinct nodes across 1.8M operations.
    nodes: Vec<Varnode>,
}

impl Program {
    #[inline]
    fn operation(&self, index: usize) -> Operation {
        let op = &self.operations[index];
        let node = |slot: usize| self.nodes[op.nodes[slot] as usize];
        Operation {
            opcode: op.opcode,
            output: node(0),
            inputs: [node(1), node(2), node(3)],
        }
    }

    #[inline]
    fn find(&self, pc: u64) -> Option<usize> {
        self.instructions
            .binary_search_by_key(&pc, |instruction| instruction.address)
            .ok()
    }
}

fn decompress_gz(bytes: &[u8]) -> Result<Vec<u8>, String> {
    let expected = bytes
        .get(bytes.len().saturating_sub(4)..)
        .and_then(|tail| tail.try_into().ok())
        .map(u32::from_le_bytes)
        .unwrap_or(0) as usize;
    let mut decoder = GzDecoder::new(bytes);
    let mut out = Vec::with_capacity(expected);
    decoder
        .read_to_end(&mut out)
        .map_err(|e| format!("gzip: {e}"))?;
    Ok(out)
}

struct ByteReader<R: Read> {
    inner: R,
    buf: Vec<u8>,
    pos: usize,
    len: usize,
}

impl<R: Read> ByteReader<R> {
    fn new(inner: R) -> Self {
        Self {
            inner,
            buf: vec![0u8; 256 * 1024],
            pos: 0,
            len: 0,
        }
    }

    #[inline]
    fn take(&mut self, n: usize) -> Result<&[u8], String> {
        if self.len - self.pos < n {
            let rem = self.len - self.pos;
            self.buf.copy_within(self.pos..self.len, 0);
            self.pos = 0;
            self.len = rem;
            while self.len < n {
                let got = self.inner.read(&mut self.buf[self.len..]);
                match got {
                    Ok(0) => return Err("truncated operation program".into()),
                    Ok(got) => self.len += got,
                    Err(e) => return Err(format!("gzip: {e}")),
                }
            }
        }
        let out = &self.buf[self.pos..self.pos + n];
        self.pos += n;
        Ok(out)
    }

    fn finish(&mut self) -> Result<(), String> {
        if self.len > self.pos {
            return Err("unexpected bytes in operation program".into());
        }
        let mut next = [0u8; 1];
        if self.inner.read(&mut next).map_err(|e| format!("gzip: {e}"))? != 0 {
            return Err("unexpected bytes in operation program".into());
        }
        Ok(())
    }
}

struct NodeIds {
    keys: Vec<[u8; 10]>,
    ids: Vec<u16>,
}

impl NodeIds {
    fn new() -> Self {
        Self {
            keys: vec![[0u8; 10]; 1 << 16],
            ids: vec![u16::MAX; 1 << 16],
        }
    }

    #[inline]
    fn slot(key: &[u8; 10]) -> usize {
        let a = u64::from_le_bytes(key[..8].try_into().unwrap());
        let b = u16::from_le_bytes(key[8..10].try_into().unwrap()) as u64;
        let mut x = a ^ b.wrapping_mul(0x9e37_79b9_7f4a_7c15);
        x ^= x >> 30;
        x = x.wrapping_mul(0xbf58_476d_1ce4_e5b9);
        x ^= x >> 27;
        (x as usize) & 0xffff
    }

    fn insert(&mut self, key: [u8; 10], id: u16) {
        let mut slot = Self::slot(&key);
        while self.ids[slot] != u16::MAX {
            slot = (slot + 1) & 0xffff;
        }
        self.keys[slot] = key;
        self.ids[slot] = id;
    }

    #[inline]
    fn intern(&mut self, key: &[u8; 10], nodes: &mut Vec<Varnode>) -> Result<u16, String> {
        let mut slot = Self::slot(key);
        loop {
            let id = self.ids[slot];
            if id == u16::MAX {
                let space = key[0];
                let size = key[1];
                let offset = u64::from_le_bytes(key[2..10].try_into().unwrap());
                if space > SPACE_UNIQUE || size > 16 {
                    return Err(format!("invalid operand: space={space} size={size}"));
                }
                let next = u16::try_from(nodes.len()).map_err(|_| "too many distinct operands")?;
                nodes.push(Varnode { space, size, offset });
                self.keys[slot] = *key;
                self.ids[slot] = next;
                return Ok(next);
            }
            if self.keys[slot] == *key {
                return Ok(id);
            }
            slot = (slot + 1) & 0xffff;
        }
    }
}

fn parse_program(bytes: &[u8]) -> Result<Program, String> {
    let mut input = ByteReader::new(GzDecoder::new(bytes));
    let header = input.take(13)?;
    if &header[..5] != b"SPCP1" {
        return Err("invalid operation program".into());
    }
    let instruction_count = u32::from_le_bytes(header[5..9].try_into().unwrap()) as usize;
    let operation_count = u32::from_le_bytes(header[9..13].try_into().unwrap()) as usize;
    if instruction_count > 1_000_000 {
        return Err("invalid operation program".into());
    }
    let mut instructions = Vec::with_capacity(instruction_count);
    let mut operations = Vec::with_capacity(operation_count);
    let mut nodes = Vec::with_capacity(30_000);
    nodes.push(Varnode::default());
    let mut ids = NodeIds::new();
    ids.insert([0u8; 10], 0);
    let mut previous: Option<u64> = None;
    for index in 0..instruction_count {
        let raw = input.take(13)?;
        let address = u64::from_le_bytes(raw[..8].try_into().unwrap());
        let size = raw[8];
        let ops_count = u16::from_le_bytes(raw[9..11].try_into().unwrap());
        let reserved = u16::from_le_bytes(raw[11..13].try_into().unwrap());
        if reserved != 0 {
            return Err(format!(
                "invalid instruction header {index}: reserved={reserved}"
            ));
        }
        if previous.is_some_and(|last| address <= last) {
            return Err(format!("unsorted or duplicate instruction address {address:#x}"));
        }
        previous = Some(address);
        let ops_start = operations.len() as u32;
        for _ in 0..ops_count {
            let (opcode, inputs);
            {
                let head = input.take(2)?;
                opcode = head[0];
                inputs = head[1];
            }
            if opcode > 49 || inputs > 3 {
                return Err("invalid operation".into());
            }
            let operands = input.take(10 * (inputs as usize + 1))?;
            let mut packed = PackedOperation {
                opcode,
                nodes: [0; 4],
            };
            for (slot, id) in packed.nodes[..=inputs as usize].iter_mut().enumerate() {
                let key: [u8; 10] = operands[slot * 10..slot * 10 + 10].try_into().unwrap();
                *id = ids.intern(&key, &mut nodes)?;
            }
            operations.push(packed);
        }
        instructions.push(Instruction {
            address,
            ops_start,
            ops_count,
            size,
        });
    }
    if operations.len() != operation_count {
        return Err(format!(
            "operation count mismatch: {} vs {}",
            operations.len(),
            operation_count
        ));
    }
    input.finish()?;
    Ok(Program {
        instructions,
        operations,
        nodes,
    })
}

fn program() -> Result<Arc<Program>, String> {
    static PROGRAM: OnceLock<Result<Arc<Program>, String>> = OnceLock::new();
    PROGRAM
        .get_or_init(|| Ok(Arc::new(parse_program(PROGRAM_GZ)?)))
        .clone()
}

/// Parse the operation tables once if they are not cached yet.
#[allow(dead_code)]
pub(crate) fn preload() {
    let _ = program();
}

#[test]
fn memory_reads_and_writes_across_pages() {
    let mut image = Vec::new();
    image.extend_from_slice(b"SPMEM1");
    image.extend_from_slice(&0u64.to_le_bytes());
    image.extend_from_slice(&0u64.to_le_bytes());
    image.extend_from_slice(&(K_IMAGE_HEAP + 0x1000).to_le_bytes());
    image.extend_from_slice(&3u32.to_le_bytes());
    for (address, fill) in [(0x20000u64, 0x33u8), (0x10000, 0x11), (0x11000, 0x22)] {
        image.extend_from_slice(&address.to_le_bytes());
        image.extend_from_slice(&(K_PAGE as u32).to_le_bytes());
        image.extend_from_slice(&vec![fill; K_PAGE as usize]);
    }
    let mut memory = Memory::from_image(image).unwrap();
    let mut out = [0u8; 32];
    memory.read(0x10ff0, &mut out).unwrap();
    assert!(out[..16].iter().all(|b| *b == 0x11));
    assert!(out[16..].iter().all(|b| *b == 0x22));
    memory.write(0x10ff8, &[0xaa; 16]).unwrap();
    memory.read(0x10ff8, &mut out[..16]).unwrap();
    assert_eq!(out[..16], [0xaa; 16]);
    memory.read(0x20000, &mut out[..8]).unwrap();
    assert_eq!(out[..8], [0x33; 8]);
    assert!(memory.read(0x12000, &mut out[..8]).is_err());
    // Resetting CoW memory drops dirty pages and restores base image contents.
    memory.reset();
    assert!(memory.dirty_pages.is_empty());
    memory.read(0x10ff0, &mut out).unwrap();
    assert!(out[..16].iter().all(|b| *b == 0x11));
    assert!(out[16..].iter().all(|b| *b == 0x22));
    // Partial dirty read adjacent to a clean page.
    memory.write(0x10ff8, &[0xbb; 8]).unwrap();
    assert_eq!(memory.dirty_pages.len(), 1);
    memory.read(0x10ff0, &mut out).unwrap();
    assert!(out[..8].iter().all(|b| *b == 0x11));
    assert!(out[8..16].iter().all(|b| *b == 0xbb));
    assert!(out[16..].iter().all(|b| *b == 0x22));
}

#[test]
fn packed_program_matches_resource() {
    let program = program().unwrap();
    let mut source = std::io::BufReader::new(GzDecoder::new(PROGRAM_GZ));
    let mut header = [0; 13];
    source.read_exact(&mut header).unwrap();
    let mut index = 0;
    for instruction in &program.instructions {
        source.read_exact(&mut header).unwrap();
        assert_eq!(&header[..8], &instruction.address.to_le_bytes());
        assert_eq!(header[8], instruction.size);
        assert_eq!(&header[9..11], &instruction.ops_count.to_le_bytes());
        assert_eq!(instruction.ops_start as usize, index);
        for _ in 0..instruction.ops_count {
            let mut pair = [0; 2];
            source.read_exact(&mut pair).unwrap();
            let op = program.operation(index);
            assert_eq!(op.opcode, pair[0]);
            for (slot, node) in std::iter::once(op.output).chain(op.inputs).enumerate() {
                let mut raw = [0; 10];
                if slot <= pair[1] as usize {
                    source.read_exact(&mut raw).unwrap();
                }
                assert_eq!([node.space, node.size], raw[..2]);
                assert_eq!(node.offset.to_le_bytes(), raw[2..]);
            }
            index += 1;
        }
    }
    assert_eq!(index, program.operations.len());
    assert_eq!(source.read(&mut header).unwrap(), 0);
}

fn parse_imports() -> Vec<(u64, &'static str)> {
    let mut out = Vec::with_capacity(600);
    for line in IMPORTS_INC.lines() {
        let l = line.trim().trim_end_matches(',');
        if !l.starts_with('{') || !l.ends_with('}') {
            continue;
        }
        let inner = &l[1..l.len() - 1];
        let Some((addr_s, name_s)) = inner.split_once(',') else {
            continue;
        };
        let addr_s = addr_s
            .trim()
            .trim_end_matches("ULL")
            .trim_start_matches("0x");
        let Ok(addr) = u64::from_str_radix(addr_s, 16) else {
            continue;
        };
        let name = name_s.trim().trim_matches('"');
        out.push((addr, name));
    }
    out.sort_by_key(|(addr, _)| *addr);
    out
}

fn imports() -> &'static [(u64, &'static str)] {
    static IMPORTS: OnceLock<Vec<(u64, &'static str)>> = OnceLock::new();
    IMPORTS.get_or_init(parse_imports).as_slice()
}

/// Each memory page in the decompressed resource is preceded by its 12-byte
/// address/length record. Keep page data in that buffer instead of copying the
/// whole image into separate segment vectors when opening the engine.
const PAGE_RECORD: usize = K_PAGE as usize + 12;

struct Segment {
    start: u64,
    offset: usize,
    pages: usize,
}

struct BaseMemory {
    data: Vec<u8>,
    segments: Vec<Segment>,
    base: u64,
    fsbase: u64,
    initial_heap: u64,
}

impl BaseMemory {
    fn from_image(image: Vec<u8>) -> Result<Self, String> {
        if image.len() < 34 || &image[..6] != b"SPMEM1" {
            return Err("invalid memory image".into());
        }
        let base = u64::from_le_bytes(image[6..14].try_into().unwrap());
        let fsbase = u64::from_le_bytes(image[14..22].try_into().unwrap());
        let initial_heap = u64::from_le_bytes(image[22..30].try_into().unwrap());
        if initial_heap < K_IMAGE_HEAP || initial_heap > K_IMAGE_HEAP + K_HEAP_SIZE {
            return Err("invalid heap in memory image".into());
        }
        let count = u32::from_le_bytes(image[30..34].try_into().unwrap()) as usize;
        let mut pos = 34usize;
        let mut pages: Vec<(u64, usize)> = Vec::with_capacity(count);
        for i in 0..count {
            if pos + 12 > image.len() {
                return Err(format!("truncated memory image page {i}"));
            }
            let address = u64::from_le_bytes(image[pos..pos + 8].try_into().unwrap());
            let length = u32::from_le_bytes(image[pos + 8..pos + 12].try_into().unwrap()) as usize;
            pos += 12;
            if length != K_PAGE as usize {
                return Err(format!("invalid memory page length {length}"));
            }
            let end = pos + length;
            if end > image.len() {
                return Err("truncated memory image".into());
            }
            pages.push((address, pos));
            pos = end;
        }
        if pos != image.len() {
            return Err("unexpected bytes in memory image".into());
        }
        pages.sort_by_key(|(addr, _)| *addr);
        let mut segments: Vec<Segment> = Vec::new();
        let mut start = 0;
        while start < pages.len() {
            let (first, offset) = pages[start];
            let mut end = start + 1;
            while end < pages.len()
                && pages[end].0 == pages[end - 1].0 + K_PAGE
                && pages[end].1 == pages[end - 1].1 + PAGE_RECORD
            {
                end += 1;
            }
            segments.push(Segment {
                start: first,
                offset,
                pages: end - start,
            });
            start = end;
        }
        Ok(Self {
            data: image,
            segments,
            base,
            fsbase,
            initial_heap,
        })
    }

    #[inline]
    fn find_page(&self, page_addr: u64) -> Option<usize> {
        let idx = self.segments.partition_point(|s| s.start <= page_addr);
        if idx == 0 {
            return None;
        }
        let seg = &self.segments[idx - 1];
        if page_addr >= seg.start + (seg.pages as u64) * K_PAGE {
            return None;
        }
        let page_idx = ((page_addr - seg.start) / K_PAGE) as usize;
        Some(seg.offset + page_idx * PAGE_RECORD)
    }
}

fn base_memory() -> Result<Arc<BaseMemory>, String> {
    static BASE_MEMORY: OnceLock<Result<Arc<BaseMemory>, String>> = OnceLock::new();
    BASE_MEMORY
        .get_or_init(|| {
            let raw = decompress_gz(MEMORY_GZ)?;
            Ok(Arc::new(BaseMemory::from_image(raw)?))
        })
        .clone()
}

pub(crate) struct Memory {
    base: Arc<BaseMemory>,
    zero_ranges: Vec<(u64, u64)>,
    dirty_pages: HashMap<u64, Box<[u8; K_PAGE as usize]>>,
}

impl Memory {
    fn from_base(base: Arc<BaseMemory>) -> Self {
        let chain_stack_start = K_CHAIN_STACK - 0x20_0000;
        let chain_stack_end = (K_CHAIN_THREAD + 0x1_0000 + 0xfff) & !0xfff;
        let chain_ctx_start = K_CHAIN_CONTEXT - 0x1000;
        let chain_ctx_end = K_CHAIN_CONTEXT + K_CHAIN_ARENA;
        Self {
            base,
            zero_ranges: vec![
                (K_IMAGE_HEAP, K_IMAGE_HEAP + K_HEAP_SIZE),
                (chain_stack_start, chain_stack_end),
                (chain_ctx_start, chain_ctx_end),
            ],
            dirty_pages: HashMap::new(),
        }
    }

    #[cfg(test)]
    fn from_image(image: Vec<u8>) -> Result<Self, String> {
        Ok(Self::from_base(Arc::new(BaseMemory::from_image(image)?)))
    }

    #[inline]
    fn in_zero_range(&self, page_addr: u64) -> bool {
        let end = page_addr.saturating_add(K_PAGE);
        self.zero_ranges
            .iter()
            .any(|&(start, stop)| page_addr >= start && end <= stop)
    }

    fn reset(&mut self) {
        self.dirty_pages.clear();
        self.dirty_pages.shrink_to_fit();
    }

    pub(crate) fn read(&self, address: u64, out: &mut [u8]) -> Result<(), String> {
        if out.is_empty() {
            return Ok(());
        }
        let mut cur = address;
        let mut done = 0;
        while done < out.len() {
            let page_addr = cur & !(K_PAGE - 1);
            let within = (cur & (K_PAGE - 1)) as usize;
            let chunk = (K_PAGE as usize - within).min(out.len() - done);
            if let Some(page) = self.dirty_pages.get(&page_addr) {
                out[done..done + chunk].copy_from_slice(&page[within..within + chunk]);
            } else if let Some(page_src) = self.base.find_page(page_addr) {
                let src = page_src + within;
                out[done..done + chunk].copy_from_slice(&self.base.data[src..src + chunk]);
            } else if self.in_zero_range(page_addr) {
                out[done..done + chunk].fill(0);
            } else {
                return Err(format!(
                    "invalid memory access at {address:#x} ({} bytes)",
                    out.len()
                ));
            }
            done += chunk;
            cur = cur.checked_add(chunk as u64).ok_or_else(|| "address overflow".to_string())?;
        }
        Ok(())
    }

    pub(crate) fn write(&mut self, address: u64, data: &[u8]) -> Result<(), String> {
        if data.is_empty() {
            return Ok(());
        }
        let mut cur = address;
        let mut done = 0;
        while done < data.len() {
            let page_addr = cur & !(K_PAGE - 1);
            let within = (cur & (K_PAGE - 1)) as usize;
            let chunk = (K_PAGE as usize - within).min(data.len() - done);
            if !self.dirty_pages.contains_key(&page_addr) {
                let copy = if let Some(page_src) = self.base.find_page(page_addr) {
                    let mut buf = Box::new([0u8; K_PAGE as usize]);
                    buf.copy_from_slice(&self.base.data[page_src..page_src + K_PAGE as usize]);
                    buf
                } else if self.in_zero_range(page_addr) {
                    Box::new([0u8; K_PAGE as usize])
                } else {
                    return Err(format!(
                        "invalid memory access at {address:#x} ({} bytes)",
                        data.len()
                    ));
                };
                self.dirty_pages.insert(page_addr, copy);
            }
            let page = self.dirty_pages.get_mut(&page_addr).unwrap();
            page[within..within + chunk].copy_from_slice(&data[done..done + chunk]);
            done += chunk;
            cur = cur.checked_add(chunk as u64).ok_or_else(|| "address overflow".to_string())?;
        }
        Ok(())
    }

    pub(crate) fn read_u8(&self, address: u64) -> Result<u8, String> {
        let mut b = [0u8; 1];
        self.read(address, &mut b)?;
        Ok(b[0])
    }

    pub(crate) fn write_u8(&mut self, address: u64, value: u8) -> Result<(), String> {
        self.write(address, &[value])
    }

    #[allow(dead_code)]
    pub(crate) fn read_u16(&self, address: u64) -> Result<u16, String> {
        let mut b = [0u8; 2];
        self.read(address, &mut b)?;
        Ok(u16::from_le_bytes(b))
    }

    #[allow(dead_code)]
    pub(crate) fn write_u16(&mut self, address: u64, value: u16) -> Result<(), String> {
        self.write(address, &value.to_le_bytes())
    }

    pub(crate) fn read_u32(&self, address: u64) -> Result<u32, String> {
        let mut b = [0u8; 4];
        self.read(address, &mut b)?;
        Ok(u32::from_le_bytes(b))
    }

    pub(crate) fn write_u32(&mut self, address: u64, value: u32) -> Result<(), String> {
        self.write(address, &value.to_le_bytes())
    }

    pub(crate) fn read_u64(&self, address: u64) -> Result<u64, String> {
        let mut b = [0u8; 8];
        self.read(address, &mut b)?;
        Ok(u64::from_le_bytes(b))
    }

    pub(crate) fn write_u64(&mut self, address: u64, value: u64) -> Result<(), String> {
        self.write(address, &value.to_le_bytes())
    }
}

pub(crate) struct PcodeRuntime {
    base: u64,
    fsbase: u64,
    heap: u64,
    pc: u64,
    entropy_offset: usize,
    entropy_override: Vec<u8>,
    registers: Vec<u8>,
    temporaries: Vec<u8>,
    memory: Memory,
    imports: &'static [(u64, &'static str)],
}

impl PcodeRuntime {
    pub(crate) fn new() -> Result<Self, String> {
        let base_mem = base_memory()?;
        // Verify program parses up front so failures are reported at open time.
        program()?;
        let base = base_mem.base;
        let fsbase = base_mem.fsbase;
        let heap = base_mem.initial_heap;
        Ok(Self {
            base,
            fsbase,
            heap,
            pc: 0,
            entropy_offset: 0,
            entropy_override: Vec::new(),
            registers: vec![0u8; 0x1400],
            temporaries: vec![0u8; 0x34c000],
            memory: Memory::from_base(base_mem),
            imports: imports(),
        })
    }

    pub(crate) fn reset(&mut self) {
        self.heap = self.memory.base.initial_heap;
        self.fsbase = self.memory.base.fsbase;
        self.pc = 0;
        self.entropy_offset = 0;
        self.entropy_override.clear();
        self.registers.fill(0);
        self.memory.reset();
    }

    #[cfg(test)]
    pub(crate) fn set_entropy(&mut self, data: &[u8]) {
        self.entropy_override.clear();
        self.entropy_override.extend_from_slice(data);
        self.entropy_offset = 0;
    }

    fn reg64(&self, offset: usize) -> u64 {
        u64::from_le_bytes(self.registers[offset..offset + 8].try_into().unwrap())
    }

    fn set_reg64(&mut self, offset: usize, value: u64) {
        self.registers[offset..offset + 8].copy_from_slice(&value.to_le_bytes());
    }

    fn external(&self, address: u64) -> Option<&'static str> {
        self.imports
            .binary_search_by_key(&address, |(a, _)| *a)
            .ok()
            .map(|i| self.imports[i].1)
    }

    fn allocate(&mut self, size: u64, zeroed: bool) -> Result<u64, String> {
        self.heap = (self.heap + 15) & !15;
        let result = self.heap;
        let increment = if size == 0 { 1 } else { size };
        self.heap = self
            .heap
            .checked_add(increment)
            .ok_or_else(|| "heap overflow".to_string())?;
        if self.heap > K_IMAGE_HEAP + K_HEAP_SIZE {
            return Err("heap exhausted".into());
        }
        if zeroed && size > 0 {
            let zeros = vec![0u8; size as usize];
            self.memory.write(result, &zeros)?;
        }
        Ok(result)
    }

    fn prepare_chain(&mut self, response: &[u8]) -> Result<(), String> {
        let rdi = K_CHAIN_CONTEXT + 0x1_0000;
        let rsi = K_CHAIN_CONTEXT + 0x100_0000;
        let entry_registers: [u64; 16] = [
            K_CHAIN_CONTEXT,
            0x10,
            K_CHAIN_CONTEXT,
            rsi - 0x18,
            K_CHAIN_STACK,
            K_CHAIN_CONTEXT + 0x101_0000,
            rsi,
            rdi,
            4,
            K_CHAIN_CONTEXT + 0x100_8000,
            0x40,
            0x40,
            K_CHAIN_CONTEXT - 0x48,
            K_CHAIN_CONTEXT + 0x102_0000,
            rdi,
            rsi,
        ];
        self.memory.write_u64(K_CHAIN_THREAD, K_CHAIN_THREAD)?;
        self.memory.write_u64(K_CHAIN_THREAD - 0x40, K_CHAIN_BLOCK)?;
        self.memory.write_u8(K_CHAIN_CONTEXT, 0x21)?;
        self.memory.write_u64(K_CHAIN_CONTEXT + 8, 24)?;
        self.memory.write_u64(K_CHAIN_CONTEXT + 0x10, K_CHAIN_BUFFER)?;
        self.memory.write(K_CHAIN_BUFFER, response)?;

        const REG_OFFSETS: [usize; 16] = [
            0x0, 0x8, 0x10, 0x18, 0x20, 0x28, 0x30, 0x38, 0x80, 0x88, 0x90, 0x98, 0xa0, 0xa8, 0xb0,
            0xb8,
        ];
        for (offset, value) in REG_OFFSETS.into_iter().zip(entry_registers) {
            self.set_reg64(offset, value);
        }
        self.fsbase = K_CHAIN_THREAD;
        self.set_reg64(0x110, self.fsbase);
        self.registers[0x1090..0x1094].copy_from_slice(&0x1f80u32.to_le_bytes());
        self.registers[0x204] = 1;
        self.registers[0x209] = 1;
        self.set_reg64(0x280, 0x212);
        Ok(())
    }

    fn return_external(&mut self, value: u64) -> Result<(), String> {
        let stack = self.reg64(0x20);
        let destination = self.memory.read_u64(stack)?;
        for offset in [0x8, 0x10, 0x30, 0x38, 0x80, 0x88, 0x90, 0x98] {
            self.set_reg64(offset, 0);
        }
        self.set_reg64(0, value);
        self.set_reg64(0x20, stack + 8);
        self.pc = destination;
        Ok(())
    }

    fn emulate_find_object(&mut self) -> Result<(), String> {
        let result = self.reg64(0x30);
        let address = self.reg64(0x38);
        if address < self.base || address >= self.base + K_MODULE_SIZE {
            return Err(format!("object lookup outside the module at {address:#x}"));
        }
        let magic = self.memory.read_u32(self.base)?;
        if magic != 0x464c_457f {
            return Err("module image has no ELF header".into());
        }
        let offset = self.memory.read_u64(self.base + 0x20)?;
        let entry_size = self.memory.read_u16(self.base + 0x36)?;
        let count = self.memory.read_u16(self.base + 0x38)?;
        let mut eh_frame = 0u64;
        let mut eh_frame_hdr = 0u64;
        let mut header_size = 0u64;
        for index in 0..count {
            let entry = self.base + offset + (index as u64) * (entry_size as u64);
            let kind = self.memory.read_u32(entry)?;
            let vaddr = self.memory.read_u64(entry + 0x10)?;
            let filesz = self.memory.read_u64(entry + 0x20)?;
            if kind == 0x6474_e550 {
                eh_frame = self.base + vaddr;
            } else if kind == 0x6474_e551 {
                eh_frame_hdr = self.base + vaddr;
                header_size = filesz;
            }
        }
        let fields: [u64; 7] = [
            0,
            self.base,
            self.base + K_MODULE_SIZE,
            0,
            eh_frame,
            eh_frame_hdr,
            header_size,
        ];
        for (i, field) in fields.into_iter().enumerate() {
            self.memory.write_u64(result + (i as u64) * 8, field)?;
        }
        let stack = self.reg64(0x20);
        let destination = self.memory.read_u64(stack)?;
        self.set_reg64(0x0, 0);
        self.set_reg64(0x10, self.base + K_MODULE_SIZE);
        self.set_reg64(0x90, result);
        self.set_reg64(0x20, stack + 8);
        self.pc = destination;
        Ok(())
    }

    fn run_external(&mut self) -> Result<(), String> {
        let name = self
            .external(self.pc)
            .ok_or_else(|| format!("unknown external call at {:#x}", self.pc))?;
        let first = self.reg64(0x38);
        let second = self.reg64(0x30);
        let third = self.reg64(0x10);
        match name {
            "memcpy" | "memmove" => {
                let len = third as usize;
                let mut data = vec![0u8; len];
                self.memory.read(second, &mut data)?;
                self.memory.write(first, &data)?;
                self.return_external(first)
            }
            "memset" => {
                let len = third as usize;
                let data = vec![second as u8; len];
                self.memory.write(first, &data)?;
                self.return_external(first)
            }
            "malloc" | "realloc" => {
                let ptr = self.allocate(first, false)?;
                self.return_external(ptr)
            }
            "aligned_alloc" => {
                let ptr = self.allocate(second, false)?;
                self.return_external(ptr)
            }
            "calloc" => {
                let ptr = self.allocate(first.wrapping_mul(second), true)?;
                self.return_external(ptr)
            }
            "read" => {
                let len = third as usize;
                let mut data = vec![0u8; len];
                if self.entropy_override.is_empty() {
                    let source = &ENTROPY;
                    for (i, b) in data.iter_mut().enumerate() {
                        *b = source[(self.entropy_offset + i) % source.len()];
                    }
                    self.entropy_offset = (self.entropy_offset + len) % source.len();
                } else {
                    let source_len = self.entropy_override.len();
                    let source = self.entropy_override.clone();
                    for (i, b) in data.iter_mut().enumerate() {
                        *b = source[(self.entropy_offset + i) % source_len];
                    }
                    self.entropy_offset = (self.entropy_offset + len) % source_len;
                }
                self.memory.write(second, &data)?;
                self.return_external(third)
            }
            "__errno_location" => self.return_external(self.fsbase + 0x800),
            "strerror_r" => self.return_external(second),
            "fwrite" => self.return_external(third),
            "strlen" | "strnlen" => {
                let mut length = 0u64;
                loop {
                    let byte = self.memory.read_u8(first + length)?;
                    length += 1;
                    if byte == 0 {
                        break;
                    }
                }
                self.return_external(length - 1)
            }
            "__stack_chk_fail" | "__assert_fail" | "abort" => {
                Err(format!("fatal external call: {name}"))
            }
            "open" => self.return_external(3),
            "free" => self.return_external(8),
            "dlsym" => self.return_external(K_FIND_OBJECT),
            _ => self.return_external(0),
        }
    }

    fn get(&self, node: &Varnode) -> Result<u128, String> {
        let value = match node.space {
            SPACE_NONE => 0,
            SPACE_CONSTANT => node.offset as u128,
            SPACE_RAM => {
                let size = node.size as usize;
                let mut buf = [0u8; 16];
                self.memory.read(node.offset, &mut buf[..size])?;
                u128::from_le_bytes(buf)
            }
            SPACE_REG => {
                let o = node.offset as usize;
                let s = node.size as usize;
                if s == 0 {
                    0
                } else {
                    if o + s > self.registers.len() {
                        return Err("register outside state".into());
                    }
                    let mut buf = [0u8; 16];
                    buf[..s].copy_from_slice(&self.registers[o..o + s]);
                    u128::from_le_bytes(buf)
                }
            }
            SPACE_UNIQUE => {
                let o = node.offset as usize;
                let s = node.size as usize;
                if s == 0 {
                    0
                } else {
                    if o + s > self.temporaries.len() {
                        return Err("temporary value outside state".into());
                    }
                    let mut buf = [0u8; 16];
                    buf[..s].copy_from_slice(&self.temporaries[o..o + s]);
                    u128::from_le_bytes(buf)
                }
            }
            _ => return Err("invalid varnode space".into()),
        };
        Ok(value & mask(node.size))
    }

    fn put(&mut self, node: &Varnode, value: u128) -> Result<(), String> {
        let value = value & mask(node.size);
        match node.space {
            SPACE_NONE => {}
            SPACE_CONSTANT => return Err("write to constant".into()),
            SPACE_RAM => {
                let size = node.size as usize;
                let buf = value.to_le_bytes();
                self.memory.write(node.offset, &buf[..size])?;
            }
            SPACE_REG => {
                let o = node.offset as usize;
                let s = node.size as usize;
                if s > 0 {
                    if o + s > self.registers.len() {
                        return Err("register outside state".into());
                    }
                    let buf = value.to_le_bytes();
                    self.registers[o..o + s].copy_from_slice(&buf[..s]);
                }
            }
            SPACE_UNIQUE => {
                let o = node.offset as usize;
                let s = node.size as usize;
                if s > 0 {
                    if o + s > self.temporaries.len() {
                        return Err("temporary value outside state".into());
                    }
                    let buf = value.to_le_bytes();
                    self.temporaries[o..o + s].copy_from_slice(&buf[..s]);
                }
            }
            _ => return Err("invalid varnode space".into()),
        }
        Ok(())
    }

    fn execute(&mut self, prog: &Program, instruction: Instruction) -> Result<(), String> {
        let mut next = self.pc.wrapping_add(instruction.size as u64);
        let ops_start = instruction.ops_start as usize;
        let ops_count = instruction.ops_count as usize;
        let mut index = 0usize;
        while index < ops_count {
            let op = prog.operation(ops_start + index);
            let inputs = &op.inputs;
            let direct_control = matches!(op.opcode, 3 | 4 | 6) && inputs[0].space == SPACE_RAM;
            let a = if direct_control {
                inputs[0].offset as u128
            } else {
                self.get(&inputs[0])?
            };
            let b = self.get(&inputs[1])?;
            let mut result = 0u128;
            let size = op.output.size;
            let mut next_index = index + 1;
            match op.opcode {
                0 => result = a, // copy
                1 => {
                    let mut buf = [0u8; 16];
                    let s = size as usize;
                    if s > 0 {
                        self.memory.read(low(b), &mut buf[..s])?;
                    }
                    result = u128::from_le_bytes(buf);
                }
                2 => {
                    let value = self.get(&inputs[2])?;
                    let s = inputs[2].size as usize;
                    let buf = value.to_le_bytes();
                    self.memory.write(low(b), &buf[..s])?;
                }
                3 | 4 => {
                    let take = op.opcode == 3 || b != 0;
                    if take {
                        if inputs[0].space == SPACE_CONSTANT {
                            let offset = inputs[0].offset as i64;
                            let target = (index as i64 + offset).max(0) as usize;
                            next_index = target;
                        } else {
                            next = low(a);
                            next_index = ops_count;
                        }
                    }
                }
                5 => {
                    if inputs[0].space == SPACE_CONSTANT {
                        let offset = inputs[0].offset as i64;
                        let target = (index as i64 + offset).max(0) as usize;
                        next_index = target;
                    } else {
                        next = low(a);
                        next_index = ops_count;
                    }
                }
                6 | 7 => {
                    next = low(a);
                    next_index = ops_count;
                }
                8 => {
                    next = low(a);
                    next_index = ops_count;
                }
                9 => result = (a == b) as u128,
                10 => result = (a != b) as u128,
                11 => result = (a < b) as u128,
                12 => {
                    result = (signed_value(a, inputs[0].size)
                        < signed_value(b, inputs[1].size)) as u128
                }
                13 => result = a.wrapping_add(b),
                14 => result = a.wrapping_sub(b),
                15 => result = a.wrapping_mul(b),
                16 => {
                    if b == 0 {
                        return Err("division by zero".into());
                    }
                    result = a / b;
                }
                17 => {
                    let left = signed_value(a, inputs[0].size);
                    let right = signed_value(b, inputs[1].size);
                    if right == 0 {
                        return Err("Vorzeichen-division by zero".into());
                    } else if left == i128::MIN && right == -1 {
                        result = left as u128;
                    } else {
                        result = (left / right) as u128;
                    }
                }
                18 => {
                    if b == 0 {
                        return Err("remainder division by zero".into());
                    }
                    result = a % b;
                }
                19 => {
                    let left = signed_value(a, inputs[0].size);
                    let right = signed_value(b, inputs[1].size);
                    if right == 0 {
                        return Err("Vorzeichen-remainder division by zero".into());
                    } else if left == i128::MIN && right == -1 {
                        result = 0;
                    } else {
                        result = (left % right) as u128;
                    }
                }
                20 => result = a & b,
                21 => result = a | b,
                22 => result = a ^ b,
                23 => {
                    result = if b >= (inputs[0].size as u128) * 8 {
                        0
                    } else {
                        a << low(b)
                    };
                }
                24 => {
                    result = if b >= (inputs[0].size as u128) * 8 {
                        0
                    } else {
                        a >> low(b)
                    };
                }
                25 => {
                    result = if b >= (inputs[0].size as u128) * 8 {
                        if signed_value(a, inputs[0].size) < 0 {
                            mask(size)
                        } else {
                            0
                        }
                    } else {
                        (signed_value(a, inputs[0].size) >> low(b)) as u128
                    };
                }
                26 => result = (a > mask(inputs[0].size) - b) as u128,
                27 => {
                    let value = a.wrapping_add(b) & mask(inputs[0].size);
                    let sign = 1u128 << (inputs[0].size as u32 * 8 - 1);
                    result = (((a ^ value) & (b ^ value) & sign) != 0) as u128;
                }
                28 => {
                    let value = a.wrapping_sub(b) & mask(inputs[0].size);
                    let sign = 1u128 << (inputs[0].size as u32 * 8 - 1);
                    result = (((a ^ b) & (a ^ value) & sign) != 0) as u128;
                }
                29 => result = a,
                30 => result = signed_value(a, inputs[0].size) as u128,
                31 => result = !a,
                32 => result = a.wrapping_neg(),
                33 => result = (a == 0) as u128,
                34 => result = ((a != 0) && (b != 0)) as u128,
                35 => result = ((a != 0) || (b != 0)) as u128,
                36 => result = ((a != 0) != (b != 0)) as u128,
                37 => {
                    let high = (a >> 64) as u64;
                    let lo = low(a);
                    result = (high.count_ones() + lo.count_ones()) as u128;
                }
                38 => result = a >> (low(b) * 8),
                39 => {
                    if inputs[0].size != 8 || inputs[1].size != 8 || size != 8 {
                        return Err("unsupported floating-point width".into());
                    }
                    let x = f64::from_bits(low(a));
                    let y = f64::from_bits(low(b));
                    result = (x * y).to_bits() as u128;
                }
                40 => {
                    if inputs[0].size != 8 || size != 8 {
                        return Err("unsupported floating-point conversion".into());
                    }
                    let v = f64::from_bits(low(a));
                    result = (v as i64) as u64 as u128;
                }
                41 => {
                    if low(a) != 0x11 && low(a) != 0x12 {
                        return Err(format!(
                            "unsupported processor operation {:#x} at {:#x}",
                            low(a),
                            self.pc
                        ));
                    }
                }
                42 => result = float_bits(signed_value(a, inputs[0].size) as f64, size),
                43 => {
                    result = float_bits(
                        as_f64(a, inputs[0].size) / as_f64(b, inputs[1].size),
                        size,
                    )
                }
                44 => result = (as_f64(a, inputs[0].size) == as_f64(b, inputs[1].size)) as u128,
                45 => result = (as_f64(a, inputs[0].size) < as_f64(b, inputs[1].size)) as u128,
                46 => result = as_f64(a, inputs[0].size).is_nan() as u128,
                47 => result = float_add_bits(a, b, size),
                48 => result = float_sub_bits(a, b, size),
                49 => result = float2float_bits(a, inputs[0].size, size),
                _ => return Err(format!("unsupported opcode {}", op.opcode)),
            }
            if !matches!(op.opcode, 3..=8 | 2) && op.output.space != SPACE_NONE {
                self.put(&op.output, result)?;
            }
            index = next_index;
        }
        self.pc = next;
        Ok(())
    }

    fn run(&mut self, start: u64) -> Result<[u8; 28], String> {
        self.pc = start;
        let mut key_address = 0u64;
        let program = program()?;
        let prog = &*program;
        for _step in 0..K_INSTRUCTION_LIMIT {
            if self.pc == K_STOP {
                return Err("PlayPlay derive stopped without returning a result".into());
            }
            if self.pc == self.base + K_DERIVE_ENTRY {
                key_address = self.reg64(0x10);
            }
            if self.pc == self.base + K_RESULT {
                if key_address == 0 {
                    return Err("the derivation did not provide a key address".into());
                }
                let mut result = [0u8; 28];
                self.memory.read(key_address, &mut result)?;
                return Ok(result);
            }
            if self.pc == K_FIND_OBJECT {
                self.emulate_find_object()?;
                continue;
            }
            if (K_STUB..K_STOP).contains(&self.pc) {
                self.run_external()?;
                continue;
            }
            let Some(idx) = program.find(self.pc) else {
                return Err(format!(
                    "missing instruction at {:#x} (RVA {:#x})",
                    self.pc,
                    self.pc.wrapping_sub(self.base)
                ));
            };
            let instruction = program.instructions[idx];
            self.execute(prog, instruction)?;
        }
        Err("instruction limit reached".into())
    }

    pub(crate) fn derive(&mut self, response: &[u8]) -> Result<[u8; 28], String> {
        if response.len() != 24 {
            return Err("expected a 24-byte PlayPlay response".into());
        }
        self.prepare_chain(response)?;
        self.entropy_offset = 0;
        self.run(self.base + K_CHAIN_ENTRY)
    }
}
