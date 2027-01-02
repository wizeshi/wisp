//! Static whitebox tables used by the PlayPlay Ogg block transform.

pub(crate) const TABLE_COUNT: usize = 112;
pub(crate) const TABLE_SIZE: usize = 256;

pub(crate) type Tables = [[u32; TABLE_SIZE]; TABLE_COUNT];

const fn load_tables() -> Tables {
    let bytes = include_bytes!("data/tables.bin");
    let mut out = [[0u32; TABLE_SIZE]; TABLE_COUNT];
    let mut tbl = 0;
    while tbl < TABLE_COUNT {
        let mut idx = 0;
        while idx < TABLE_SIZE {
            let p = (tbl * TABLE_SIZE + idx) * 4;
            out[tbl][idx] = u32::from_le_bytes([
                bytes[p],
                bytes[p + 1],
                bytes[p + 2],
                bytes[p + 3],
            ]);
            idx += 1;
        }
        tbl += 1;
    }
    out
}

static TABLES: Tables = load_tables();

#[inline(always)]
pub fn t(idx: usize, byte: u8) -> u32 {
    TABLES[idx][byte as usize]
}
