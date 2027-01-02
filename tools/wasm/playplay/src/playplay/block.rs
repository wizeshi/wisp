//! Whitebox block transform (port of SpotiRip-Lossless block.go, derived from Spotify 1.3.12.2781).
#![allow(non_snake_case, unused_assignments)]

use super::tables::t;

pub fn round_keys(state: &[u8; 744]) -> [u32; 52] {
    let mut keys = [0u32; 52];
    for (i, key) in keys.iter_mut().enumerate() {
        *key = state_word(state, 4 + i);
    }
    keys
}

pub fn block_transform(state: &[u8; 744], out: &mut [u8; 16]) {
    let keys = round_keys(state);
    block_transform_cached(state, &keys, out);
}

#[inline(always)]
pub fn block_transform_cached(state: &[u8; 744], keys: &[u32; 52], out: &mut [u8; 16]) {
    let words = block_transform_words(state, keys);
    set_word(out, 0, words[0]);
    set_word(out, 1, words[1]);
    set_word(out, 2, words[2]);
    set_word(out, 3, words[3]);
}

#[inline(always)]
pub fn block_transform_words(state: &[u8; 744], keys: &[u32; 52]) -> [u32; 4] {
    let mut uVar1: u32 = 0;
    let mut uVar10: u32 = 0;
    let mut uVar11: u32 = 0;
    let mut uVar12: u32 = 0;
    let mut uVar13: u32 = 0;
    let mut uVar14: u32 = 0;
    let mut uVar15: u32 = 0;
    let mut uVar16: u32 = 0;
    let mut uVar17: u32 = 0;
    let mut uVar2: u32 = 0;
    let mut uVar3: u32 = 0;
    let mut uVar5: u32 = 0;
    let mut uVar6: u32 = 0;
    let mut uVar7: u32 = 0;
    let mut uVar8: u32 = 0;
    let mut uVar9: u32 = 0;
    let mut local_68: u8 = 0;
    uVar10 = state_word(state, 1);
    uVar11 = state_word(state, 3);
    uVar7 = state_word(state, 2);
    uVar13 = state_word(state, 0);
    uVar9 = t(9, (uVar7 >> 8) as u8)
        ^ t(8, uVar7 as u8)
        ^ t(10, (uVar7 >> 16) as u8)
        ^ t(11, (uVar7 >> 24) as u8)
        ^ keys[2];
    uVar7 = t(1, (uVar13 >> 8) as u8)
        ^ t(0, uVar13 as u8)
        ^ t(2, (uVar13 >> 16) as u8)
        ^ t(3, (uVar13 >> 24) as u8)
        ^ keys[1];
    uVar10 = t(5, (uVar10 >> 8) as u8)
        ^ t(4, uVar10 as u8)
        ^ t(6, (uVar10 >> 16) as u8)
        ^ t(7, (uVar10 >> 24) as u8)
        ^ keys[3];
    uVar11 = t(13, (uVar11 >> 8) as u8)
        ^ t(12, uVar11 as u8)
        ^ t(14, (uVar11 >> 16) as u8)
        ^ t(15, (uVar11 >> 24) as u8)
        ^ keys[0];
    uVar16 = t(17, uVar7 as u8)
        ^ t(16, (uVar7 >> 24) as u8)
        ^ t(18, (uVar7 >> 8) as u8)
        ^ t(19, (uVar7 >> 16) as u8)
        ^ keys[6];
    uVar13 = t(21, uVar10 as u8)
        ^ t(20, (uVar10 >> 24) as u8)
        ^ t(22, (uVar10 >> 8) as u8)
        ^ t(23, (uVar10 >> 16) as u8)
        ^ keys[4];
    uVar10 = t(29, uVar11 as u8)
        ^ t(28, (uVar11 >> 24) as u8)
        ^ t(30, (uVar11 >> 8) as u8)
        ^ t(31, (uVar11 >> 16) as u8)
        ^ keys[7];
    uVar11 = t(25, uVar9 as u8)
        ^ t(24, (uVar9 >> 24) as u8)
        ^ t(26, (uVar9 >> 8) as u8)
        ^ t(27, (uVar9 >> 16) as u8)
        ^ keys[5];
    uVar14 = t(33, (uVar13 >> 8) as u8)
        ^ t(32, (uVar16 >> 24) as u8)
        ^ t(34, (uVar11 >> 24) as u8)
        ^ t(35, (uVar10 >> 24) as u8)
        ^ keys[8];
    uVar12 = t(37, (uVar11 >> 16) as u8)
        ^ t(36, uVar13 as u8)
        ^ t(38, (uVar10 >> 16) as u8)
        ^ t(39, (uVar16 >> 16) as u8)
        ^ keys[9];
    uVar7 = t(45, uVar16 as u8)
        ^ t(44, uVar10 as u8)
        ^ t(46, (uVar13 >> 16) as u8)
        ^ t(47, uVar11 as u8)
        ^ keys[11];
    uVar10 = t(41, (uVar10 >> 8) as u8)
        ^ t(40, (uVar11 >> 8) as u8)
        ^ t(42, (uVar16 >> 8) as u8)
        ^ t(43, (uVar13 >> 24) as u8)
        ^ keys[10];
    uVar13 = t(53, (uVar10 >> 24) as u8)
        ^ t(52, (uVar12 >> 8) as u8)
        ^ t(54, uVar7 as u8)
        ^ t(55, uVar14 as u8)
        ^ keys[12];
    uVar9 = t(49, (uVar12 >> 16) as u8)
        ^ t(48, (uVar14 >> 8) as u8)
        ^ t(50, uVar10 as u8)
        ^ t(51, (uVar7 >> 8) as u8)
        ^ keys[14];
    uVar11 = t(57, (uVar7 >> 24) as u8)
        ^ t(56, (uVar10 >> 16) as u8)
        ^ t(58, (uVar14 >> 24) as u8)
        ^ t(59, uVar12 as u8)
        ^ keys[15];
    uVar7 = t(61, (uVar14 >> 16) as u8)
        ^ t(60, (uVar7 >> 16) as u8)
        ^ t(62, (uVar12 >> 24) as u8)
        ^ t(63, (uVar10 >> 8) as u8)
        ^ keys[13];
    uVar12 = t(73, (uVar7 >> 8) as u8)
        ^ t(72, (uVar11 >> 8) as u8)
        ^ t(74, (uVar9 >> 8) as u8)
        ^ t(75, (uVar13 >> 16) as u8)
        ^ keys[17];
    uVar14 = t(77, uVar9 as u8)
        ^ t(76, uVar7 as u8)
        ^ t(78, (uVar13 >> 8) as u8)
        ^ t(79, uVar11 as u8)
        ^ keys[19];
    uVar10 = t(65, uVar13 as u8)
        ^ t(64, (uVar9 >> 24) as u8)
        ^ t(66, (uVar11 >> 24) as u8)
        ^ t(67, (uVar7 >> 24) as u8)
        ^ keys[18];
    uVar11 = t(69, (uVar11 >> 16) as u8)
        ^ t(68, (uVar13 >> 24) as u8)
        ^ t(70, (uVar7 >> 16) as u8)
        ^ t(71, (uVar9 >> 16) as u8)
        ^ keys[16];
    uVar13 = t(45, uVar10 as u8)
        ^ t(44, (uVar14 >> 8) as u8)
        ^ t(46, (uVar11 >> 16) as u8)
        ^ t(47, (uVar12 >> 8) as u8)
        ^ keys[22];
    uVar9 = t(33, (uVar11 >> 8) as u8)
        ^ t(32, (uVar10 >> 24) as u8)
        ^ t(34, uVar12 as u8)
        ^ t(35, uVar14 as u8)
        ^ keys[23];
    uVar7 = t(37, (uVar12 >> 24) as u8)
        ^ t(36, uVar11 as u8)
        ^ t(38, (uVar14 >> 24) as u8)
        ^ t(39, (uVar10 >> 16) as u8)
        ^ keys[20];
    uVar11 = t(41, (uVar14 >> 16) as u8)
        ^ t(40, (uVar12 >> 16) as u8)
        ^ t(42, (uVar10 >> 8) as u8)
        ^ t(43, (uVar11 >> 24) as u8)
        ^ keys[21];
    uVar14 = t(61, (uVar9 >> 16) as u8)
        ^ t(60, (uVar13 >> 16) as u8)
        ^ t(62, (uVar7 >> 24) as u8)
        ^ t(63, (uVar11 >> 8) as u8)
        ^ keys[24];
    uVar10 = t(53, (uVar11 >> 24) as u8)
        ^ t(52, (uVar7 >> 8) as u8)
        ^ t(54, uVar13 as u8)
        ^ t(55, uVar9 as u8)
        ^ keys[25];
    uVar12 = t(57, (uVar13 >> 24) as u8)
        ^ t(56, (uVar11 >> 16) as u8)
        ^ t(58, (uVar9 >> 24) as u8)
        ^ t(59, uVar7 as u8)
        ^ keys[26];
    uVar13 = t(49, (uVar7 >> 16) as u8)
        ^ t(48, (uVar9 >> 8) as u8)
        ^ t(50, uVar11 as u8)
        ^ t(51, (uVar13 >> 8) as u8)
        ^ keys[27];
    local_68 = uVar14 as u8;
    uVar11 = t(77, uVar13 as u8)
        ^ t(76, local_68)
        ^ t(78, (uVar10 >> 8) as u8)
        ^ t(79, uVar12 as u8)
        ^ keys[30];
    uVar9 = t(73, (uVar14 >> 8) as u8)
        ^ t(72, (uVar12 >> 8) as u8)
        ^ t(74, (uVar13 >> 8) as u8)
        ^ t(75, (uVar10 >> 16) as u8)
        ^ keys[29];
    uVar7 = t(65, uVar10 as u8)
        ^ t(64, (uVar13 >> 24) as u8)
        ^ t(66, (uVar12 >> 24) as u8)
        ^ t(67, (uVar14 >> 24) as u8)
        ^ keys[28];
    uVar10 = t(69, (uVar12 >> 16) as u8)
        ^ t(68, (uVar10 >> 24) as u8)
        ^ t(70, (uVar14 >> 16) as u8)
        ^ t(71, (uVar13 >> 16) as u8)
        ^ keys[31];
    uVar14 = t(33, (uVar10 >> 8) as u8)
        ^ t(32, (uVar7 >> 24) as u8)
        ^ t(34, uVar9 as u8)
        ^ t(35, uVar11 as u8)
        ^ keys[32];
    uVar13 = t(45, uVar7 as u8)
        ^ t(44, (uVar11 >> 8) as u8)
        ^ t(46, (uVar10 >> 16) as u8)
        ^ t(47, (uVar9 >> 8) as u8)
        ^ keys[34];
    uVar12 = t(37, (uVar9 >> 24) as u8)
        ^ t(36, uVar10 as u8)
        ^ t(38, (uVar11 >> 24) as u8)
        ^ t(39, (uVar7 >> 16) as u8)
        ^ keys[35];
    uVar10 = t(41, (uVar11 >> 16) as u8)
        ^ t(40, (uVar9 >> 16) as u8)
        ^ t(42, (uVar7 >> 8) as u8)
        ^ t(43, (uVar10 >> 24) as u8)
        ^ keys[33];
    uVar7 = t(57, (uVar13 >> 24) as u8)
        ^ t(56, (uVar10 >> 16) as u8)
        ^ t(58, (uVar14 >> 24) as u8)
        ^ t(59, uVar12 as u8)
        ^ keys[37];
    uVar9 = t(49, (uVar12 >> 16) as u8)
        ^ t(48, (uVar14 >> 8) as u8)
        ^ t(50, uVar10 as u8)
        ^ t(51, (uVar13 >> 8) as u8)
        ^ keys[38];
    uVar11 = t(53, (uVar10 >> 24) as u8)
        ^ t(52, (uVar12 >> 8) as u8)
        ^ t(54, uVar13 as u8)
        ^ t(55, uVar14 as u8)
        ^ keys[36];
    uVar10 = t(61, (uVar14 >> 16) as u8)
        ^ t(60, (uVar13 >> 16) as u8)
        ^ t(62, (uVar12 >> 24) as u8)
        ^ t(63, (uVar10 >> 8) as u8)
        ^ keys[39];
    uVar17 = t(65, uVar11 as u8)
        ^ t(64, (uVar9 >> 24) as u8)
        ^ t(66, (uVar7 >> 24) as u8)
        ^ t(67, (uVar10 >> 24) as u8)
        ^ keys[40];
    uVar8 = t(77, uVar9 as u8)
        ^ t(76, uVar10 as u8)
        ^ t(78, (uVar11 >> 8) as u8)
        ^ t(79, uVar7 as u8)
        ^ keys[43];
    uVar5 = t(69, (uVar7 >> 16) as u8)
        ^ t(68, (uVar11 >> 24) as u8)
        ^ t(70, (uVar10 >> 16) as u8)
        ^ t(71, (uVar9 >> 16) as u8)
        ^ keys[42];
    uVar15 = t(73, (uVar10 >> 8) as u8)
        ^ t(72, (uVar7 >> 8) as u8)
        ^ t(74, (uVar9 >> 8) as u8)
        ^ t(75, (uVar11 >> 16) as u8)
        ^ keys[41];
    uVar6 = t(81, (uVar5 >> 8) as u8)
        ^ t(80, (uVar17 >> 24) as u8)
        ^ t(82, uVar15 as u8)
        ^ t(83, uVar8 as u8)
        ^ keys[44];
    uVar13 = t(85, (uVar15 >> 24) as u8)
        ^ t(84, uVar5 as u8)
        ^ t(86, (uVar8 >> 24) as u8)
        ^ t(87, (uVar17 >> 16) as u8)
        ^ keys[45];
    uVar10 = t(101, uVar13 as u8);
    uVar11 = t(100, (uVar13 >> 24) as u8);
    uVar7 = t(102, (uVar13 >> 8) as u8);
    uVar13 = t(103, (uVar13 >> 16) as u8);
    uVar16 = t(89, (uVar8 >> 16) as u8)
        ^ t(88, (uVar15 >> 16) as u8)
        ^ t(90, (uVar17 >> 8) as u8)
        ^ t(91, (uVar5 >> 24) as u8)
        ^ keys[46];
    uVar9 = t(105, uVar16 as u8);
    uVar12 = t(104, (uVar16 >> 24) as u8);
    uVar14 = t(106, (uVar16 >> 8) as u8);
    uVar16 = t(107, (uVar16 >> 16) as u8);
    uVar17 = t(93, uVar17 as u8)
        ^ t(92, (uVar8 >> 8) as u8)
        ^ t(94, (uVar5 >> 16) as u8)
        ^ t(95, (uVar15 >> 8) as u8)
        ^ keys[47];
    uVar5 = t(109, uVar17 as u8);
    uVar8 = t(108, (uVar17 >> 24) as u8);
    uVar15 = t(110, (uVar17 >> 8) as u8);
    uVar17 = t(111, (uVar17 >> 16) as u8);
    uVar1 = keys[49];
    uVar2 = keys[50];
    uVar3 = keys[51];
    [
        t(97, (uVar6 >> 8) as u8)
            ^ t(96, uVar6 as u8)
            ^ t(98, (uVar6 >> 16) as u8)
            ^ t(99, (uVar6 >> 24) as u8)
            ^ keys[48],
        uVar10 ^ uVar11 ^ uVar7 ^ uVar13 ^ uVar1,
        uVar9 ^ uVar12 ^ uVar14 ^ uVar16 ^ uVar2,
        uVar5 ^ uVar8 ^ uVar15 ^ uVar17 ^ uVar3,
    ]
}

#[inline(always)]
fn state_word(state: &[u8; 744], index: usize) -> u32 {
    let o = index * 4;
    u32::from_le_bytes([state[o], state[o + 1], state[o + 2], state[o + 3]])
}

#[inline(always)]
fn set_word(out: &mut [u8; 16], index: usize, value: u32) {
    out[index * 4..index * 4 + 4].copy_from_slice(&value.to_le_bytes());
}
