//! FIPS-197 AES-128 block cipher with big-endian 128-bit CTR decryption.

const SBOX: [u8; 256] = [
    0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
    0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
    0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
    0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
    0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
    0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
    0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
    0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
    0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
    0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
    0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
    0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
    0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
    0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
    0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
    0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
];

const RCON: [u8; 10] = [0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36];

#[inline]
fn xtime(x: u8) -> u8 {
    (x << 1) ^ (((x >> 7) & 1) * 0x1b)
}

pub struct Aes128 {
    round_keys: [[u8; 16]; 11],
}

impl Aes128 {
    pub fn new(key: [u8; 16]) -> Self {
        let mut rk = [[0u8; 16]; 11];
        rk[0] = key;
        for r in 1..=10 {
            let prev = rk[r - 1];
            let mut next = [0u8; 16];
            next[0] = prev[0] ^ SBOX[prev[13] as usize] ^ RCON[r - 1];
            next[1] = prev[1] ^ SBOX[prev[14] as usize];
            next[2] = prev[2] ^ SBOX[prev[15] as usize];
            next[3] = prev[3] ^ SBOX[prev[12] as usize];
            for i in 4..16 {
                next[i] = next[i - 4] ^ prev[i];
            }
            rk[r] = next;
        }
        Self { round_keys: rk }
    }

    pub fn encrypt_block(&self, block: [u8; 16]) -> [u8; 16] {
        let mut s = block;
        for i in 0..16 {
            s[i] ^= self.round_keys[0][i];
        }

        for r in 1..10 {
            // SubBytes
            for b in &mut s {
                *b = SBOX[*b as usize];
            }
            // ShiftRows
            let t = s;
            s[1] = t[5];
            s[5] = t[9];
            s[9] = t[13];
            s[13] = t[1];

            s[2] = t[10];
            s[6] = t[14];
            s[10] = t[2];
            s[14] = t[6];

            s[3] = t[15];
            s[7] = t[3];
            s[11] = t[7];
            s[15] = t[11];

            // MixColumns
            for col in s.chunks_exact_mut(4) {
                let (a0, a1, a2, a3) = (col[0], col[1], col[2], col[3]);
                let x = a0 ^ a1 ^ a2 ^ a3;
                col[0] ^= x ^ xtime(a0 ^ a1);
                col[1] ^= x ^ xtime(a1 ^ a2);
                col[2] ^= x ^ xtime(a2 ^ a3);
                col[3] ^= x ^ xtime(a3 ^ a0);
            }

            // AddRoundKey
            let rk = &self.round_keys[r];
            for i in 0..16 {
                s[i] ^= rk[i];
            }
        }

        // Final round (no MixColumns)
        for b in &mut s {
            *b = SBOX[*b as usize];
        }
        let t = s;
        s[1] = t[5];
        s[5] = t[9];
        s[9] = t[13];
        s[13] = t[1];

        s[2] = t[10];
        s[6] = t[14];
        s[10] = t[2];
        s[14] = t[6];

        s[3] = t[15];
        s[7] = t[3];
        s[11] = t[7];
        s[15] = t[11];

        let rk = &self.round_keys[10];
        for i in 0..16 {
            s[i] ^= rk[i];
        }
        s
    }

    /// Decrypts/encrypts [data] in-place using big-endian 128-bit counter mode.
    pub fn decrypt_ctr_in_place(&self, mut counter: [u8; 16], data: &mut [u8]) {
        for chunk in data.chunks_mut(16) {
            let ks = self.encrypt_block(counter);
            for (b, k) in chunk.iter_mut().zip(ks.iter()) {
                *b ^= *k;
            }
            for byte in counter.iter_mut().rev() {
                *byte = byte.wrapping_add(1);
                if *byte != 0 {
                    break;
                }
            }
        }
    }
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

    #[test]
    fn fips_197_appendix_b() {
        let key: [u8; 16] = hex("2b7e151628aed2a6abf7158809cf4f3c").try_into().unwrap();
        let pt: [u8; 16] = hex("3243f6a8885a308d313198a2e0370734").try_into().unwrap();
        let expected: [u8; 16] = hex("3925841d02dc09fbdc118597196a0b32").try_into().unwrap();
        assert_eq!(Aes128::new(key).encrypt_block(pt), expected);
    }

    #[test]
    fn nist_sp800_38a_ctr_vector() {
        let key: [u8; 16] = hex("2b7e151628aed2a6abf7158809cf4f3c").try_into().unwrap();
        let iv: [u8; 16] = hex("f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff").try_into().unwrap();
        let pt = hex(
            "6bc1bee22e409f96e93d7e117393172a\
             ae2d8a571e03ac9c9eb76fac45af8e51\
             30c81c46a35ce411e5fbc1191a0a52ef\
             f69f2445df4f9b17ad2b417be66c3710",
        );
        let expected_ct = hex(
            "874d6191b620e3261bef6864990db6ce\
             9806f66b7970fdff8617187bb9fffdff\
             5ae4df3edbd5d35e5b4f09020db03eab\
             1e031dda2fbe03d1792170a0f3009cee",
        );
        let aes = Aes128::new(key);
        let mut buf = pt.clone();
        aes.decrypt_ctr_in_place(iv, &mut buf);
        assert_eq!(buf, expected_ct);
        aes.decrypt_ctr_in_place(iv, &mut buf);
        assert_eq!(buf, pt);
    }
}
