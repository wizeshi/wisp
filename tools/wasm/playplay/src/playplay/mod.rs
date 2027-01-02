//! PlayPlay audio decryption engine (license response -> key -> stream cipher).
//!
//! The key schedule uses the clean-room P-code runtime and semantic resources
//! from SpotiRip-Lossless (CC BY-NC-SA 4.0), targeting Spotify's 1.3.12.2781
//! Linux client protocol (PlayPlay v5, token
//! `02a83952e82860a15248ff77b7aba9bd`). Fast block transform tables and the
//! reduced cipher VM routines were ported to Rust; see `data/NOTICE.md`.

mod block;
mod cipher;
mod ciphervm;
mod pcode;
mod tables;

pub(crate) use cipher::Cipher;
pub(crate) use pcode::PcodeRuntime;
use std::fmt;

/// Validate the 24-byte PlayPlay protobuf license payload (`field 1` 16 bytes, `field 2` 4 bytes).
pub(crate) fn validate_license(response: &[u8]) -> Result<(), String> {
    if response.len() != 24 {
        return Err(format!(
            "playplay license must be exactly 24 bytes, got {}",
            response.len()
        ));
    }
    let mut has_field1 = false;
    let mut has_field2 = false;
    let mut pos = 0usize;
    while pos < response.len() {
        let tag = response[pos];
        pos += 1;
        let field = tag >> 3;
        let wire = tag & 7;
        if wire != 2 {
            return Err("invalid PlayPlay response field".into());
        }
        let len = *response
            .get(pos)
            .ok_or_else(|| "truncated PlayPlay response".to_string())? as usize;
        pos += 1;
        let end = pos
            .checked_add(len)
            .filter(|&end| end <= response.len())
            .ok_or_else(|| "truncated PlayPlay response".to_string())?;
        match field {
            1 if len == 16 && !has_field1 => has_field1 = true,
            2 if len == 4 && !has_field2 => has_field2 = true,
            _ => return Err("invalid PlayPlay response field".into()),
        }
        pos = end;
    }
    if !has_field1 {
        return Err("missing PlayPlay key field".into());
    }
    if !has_field2 {
        return Err("missing PlayPlay token field".into());
    }
    Ok(())
}

/// PlayPlay protocol constants accepted by the live backend.
#[allow(dead_code)]
pub const PLAYPLAY_VERSION: i32 = 5;
#[allow(dead_code)]
pub const PLAYPLAY_TOKEN: [u8; 16] = [
    0x02, 0xa8, 0x39, 0x52, 0xe8, 0x28, 0x60, 0xa1,
    0x52, 0x48, 0xff, 0x77, 0xb7, 0xab, 0xa9, 0xbd,
];

#[derive(Debug, Clone)]
pub struct PlayPlayError(pub String);

impl fmt::Display for PlayPlayError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for PlayPlayError {}

impl From<String> for PlayPlayError {
    fn from(s: String) -> Self {
        Self(s)
    }
}

#[allow(dead_code)]
pub struct PlayPlayEngine {
    runtime: pcode::PcodeRuntime,
    cipher: Option<Cipher>,
}

/// Parse the operation tables and cipher VM resources ahead of the first track fetch.
pub(crate) fn preload() -> Result<(), String> {
    pcode::preload()?;
    ciphervm::preload()?;
    Ok(())
}

#[allow(dead_code)]
impl PlayPlayEngine {
    pub fn new() -> Result<Self, PlayPlayError> {
        let runtime = pcode::PcodeRuntime::new().map_err(PlayPlayError)?;
        Ok(Self {
            runtime,
            cipher: None,
        })
    }

    /// Derive the 28-byte PlayPlay key record from the 24-byte license response.
    pub fn derive(&mut self, response: &[u8]) -> Result<[u8; 28], PlayPlayError> {
        validate_license(response).map_err(PlayPlayError)?;
        self.runtime.derive(response).map_err(PlayPlayError)
    }

    pub fn init_cipher(&mut self, key: &[u8; 28]) -> Result<(), PlayPlayError> {
        self.cipher = Some(Cipher::from_key(key).map_err(PlayPlayError)?);
        Ok(())
    }

    pub fn decrypt(&mut self, offset: u64, data: &mut [u8]) -> Result<(), PlayPlayError> {
        let cipher = self
            .cipher
            .as_mut()
            .ok_or_else(|| PlayPlayError("cipher is not initialized".into()))?;
        cipher.decrypt(offset, data).map_err(PlayPlayError)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const REFERENCE_RESPONSE: &str = "0a1014f2da22259bec7c2bd1aa4e3d70c5011204b8c1648f";
    const SECOND_RESPONSE: &str = "0a10ffab10fbd495f27dc23a818acd1773aa12047089d549";
    const REFERENCE_KEY: &str = "5bb81c9c5bf46703b0be1018cc567efe10ee6a204f30d36601000000";
    const SECOND_KEY: &str = "5bb81c9c5bf46703826d0db3bbcaa4592e0aa3731ed3624301000000";
    const LIVE_REFERENCE_KEY: &str = "897abeb1384952515089d711e4690432d7206a3b395af57401000000";
    const REFERENCE_VECTOR: &str = "8b2c7c89bfd78d6b11c4173782b86cf5cf03130b1ab156d0931068749c38aae5d4c8c16c336c09637b5d44d11bae8e4dceb33368e1f4d6c0ac072753c4b5f9e4";

    const LIVE_STATE: &str = "065abca946c1e265af1249df5c95c59bd9fdbee972e1d364bbe7e3e11c88fb1cd1690db6ebe321e9c9b9099bc0fa3497131ca93e5288386f4143ed0f2f5e3dd083a9ad7e83d29d8ad11edaa8167b16415dc7bbe672332bf7f5740f0530b5b1cbc6764c7d88f562894db39ddf1b30dc085ae637d8d751592bc621a3c21500f1d9e83b6820f59ccf5d5d25adeb627d2bdeca523e8e9c1739c79c7304b13febf299171297a3390bd4ca195ced598665d263f61dbf58049ad393dc934451489ebe16fa209b6821653151bfb28f1523728bcd00f52a7184768ae1e1514607651cfad52c5412ba018f91e1c5bddedb4d2eeb877265473c13a7e20d2320509ffab535e63e897795a01eb308168defd1cabce8af739c7f39458b0bc85eccf7e4bbf56a6e868a7a49374a96b42dd4b7d07059d35f42d73a5dd2fc55a4045874e364909b338560c0619d36631b11cbb2b88cc9aaae6888ff84245c80a1b9c6a82bc10569d60f40d8da14bf250643f978f8924c9e1d001946fd186bf32a6c3f79b1b0f0edc402a9cfa6f126ee629a447c4f6db6d9ddea303d531a94df15071c21c398abe78e31f6e5a30edcfb675b29be0a387e096f836610a5414e277d1f2fa203cefe994b52c732287651f481e9c25a347b5617e0ad9371cdf2d5ec3b0c48ac7522829757f7f32348385dc5e6d4b4e106beb6579e63b7a17da6ec0546d2c0ccf08c6ca7a4d866a8ca7245a929245bbb686beb2b86ba8b37ff1c0c7c854132c8fe59f8c283bf622edbf127f62dc74d642c42364c07d3fab911fdc3d74449219c5102ddcf0e471f3c9a9261ceeebd4bad30ae3dc41ae07b7f5a403a0a706fe713deda17edc1df670b08aafb28e93ec610435073d0695874fc1e6eea65b326a5ef208a7a5f6a99e30480e2849f0d6da35cb13fb59b9316d939331282e4b8904a1bab0318968e2588f5bcaf75769dcdf994ac1d957e52d1cb54f2f4016079344f001581873bd62ab0c9a297914eb2e5982277785614192f55898ddc31350971a05e0f53d58fe86cf22ccb4ec0b43c";
    const LIVE_KEYSTREAM: &str = "4bfce931c223a01bb03b8546568042c82d438aa2ff3332261a03c5d0ba668b0019fe600da68399cbd61ec36511d3b396cc6439516d27962a2dd1d52055aa629347b02d07ddb592611b5f72e7c6064c35";

    fn cipher_hex(s: &str) -> Vec<u8> {
        let b = s.as_bytes();
        (0..b.len() / 2)
            .map(|i| u8::from_str_radix(std::str::from_utf8(&b[i * 2..i * 2 + 2]).unwrap(), 16).unwrap())
            .collect()
    }

    fn patterned_input(size: usize) -> Vec<u8> {
        (0..size).map(|i| (i * 3) as u8).collect()
    }

    #[test]
    fn engine_reference_vector() {
        let response = cipher_hex(REFERENCE_RESPONSE);
        let mut engine = PlayPlayEngine::new().unwrap();
        let key = engine.derive(&response).unwrap();
        assert_eq!(key.to_vec(), cipher_hex(REFERENCE_KEY));
        engine.init_cipher(&key).unwrap();

        let mut d0 = patterned_input(64);
        engine.decrypt(0, &mut d0).unwrap();
        assert_eq!(
            d0,
            cipher_hex("4bffef38ce2cb20ea8209b6772a768e51d70bc9bc30c706352488b81ee31d15d799d0664caecebbeae65bde49554391b5cf7afc8f1b8348f857a7b91e11dd82e")
        );

        let mut d256 = patterned_input(64);
        engine.decrypt(256, &mut d256).unwrap();
        assert_eq!(d256, cipher_hex(REFERENCE_VECTOR));

        let mut d64 = patterned_input(32);
        engine.decrypt(64, &mut d64).unwrap();
        assert_eq!(
            d64,
            cipher_hex("47b32b0ed1ba807403446cc6e221661860b6b28d85b2b0d5d2197af30157182b")
        );

        let mut d67 = patterned_input(29);
        engine.decrypt(67, &mut d67).unwrap();
        assert_eq!(
            d67,
            cipher_hex("07deb39b6d144d67ffdd186d1177afa9848abbcbaca51071ea1e4e1322")
        );
    }

    #[test]
    fn engine_second_response() {
        let response = cipher_hex(SECOND_RESPONSE);
        let mut engine = PlayPlayEngine::new().unwrap();
        let key = engine.derive(&response).unwrap();
        assert_eq!(key.to_vec(), cipher_hex(SECOND_KEY));
    }

    #[test]
    fn engine_live_key_equivalence() {
        let live_key: [u8; 28] = cipher_hex(LIVE_REFERENCE_KEY).try_into().unwrap();
        let prod_key: [u8; 28] = cipher_hex(REFERENCE_KEY).try_into().unwrap();
        let live = ciphervm::derive_cipher_state(&live_key).unwrap();
        let prod = ciphervm::derive_cipher_state(&prod_key).unwrap();
        assert_eq!(live, prod);
        assert_eq!(prod.to_vec(), cipher_hex(LIVE_STATE));
    }

    #[test]
    fn engine_entropy_independence() {
        let response = cipher_hex(REFERENCE_RESPONSE);
        let mut engine = PlayPlayEngine::new().unwrap();
        engine.runtime.set_entropy(&cipher_hex("67a9a399a3d1a2eef3d3cc6e"));
        let first = engine.derive(&response).unwrap();
        engine.runtime.reset();
        engine.runtime.set_entropy(&cipher_hex("00112233445566778899aabb"));
        let second = engine.derive(&response).unwrap();
        assert_ne!(first, second);
        let s1 = ciphervm::derive_cipher_state(&first).unwrap();
        let s2 = ciphervm::derive_cipher_state(&second).unwrap();
        assert_eq!(s1, s2);
    }

    #[test]
    fn engine_repeated_derive() {
        let response = cipher_hex(REFERENCE_RESPONSE);
        let mut engine = PlayPlayEngine::new().unwrap();
        let first = engine.derive(&response).unwrap();
        engine.runtime.reset();
        let second = engine.derive(&response).unwrap();
        assert_eq!(first, second);
    }

    #[test]
    fn seek_and_piecewise_match_sequential() {
        let response = cipher_hex(REFERENCE_RESPONSE);
        let total = 1_100_000usize;
        let original: Vec<u8> = (0..total).map(|i| ((i * 31 + 7) & 0xff) as u8).collect();

        let mut e1 = PlayPlayEngine::new().unwrap();
        let key1 = e1.derive(&response).unwrap();
        e1.init_cipher(&key1).unwrap();
        let mut whole = original.clone();
        e1.decrypt(0, &mut whole).unwrap();

        let mut e2 = PlayPlayEngine::new().unwrap();
        let key2 = e2.derive(&response).unwrap();
        assert_eq!(key1, key2);
        e2.init_cipher(&key2).unwrap();

        let plan: Vec<(usize, usize)> = vec![
            (900_000, 13_337),
            (17, 500),
            (1_099_000, 999),
            (1_000, 500_000),
            (0, 16),
            (1_002, 700_000),
            (500_000, 400_000),
        ];
        for (pos, len) in plan {
            if pos >= total {
                continue;
            }
            let end = (pos + len).min(total);
            let mut buf = original[pos..end].to_vec();
            e2.decrypt(pos as u64, &mut buf).unwrap();
            assert_eq!(buf, whole[pos..end], "mismatch at offset {pos} len {}", end - pos);
        }
    }

    #[test]
    fn block_reference_vector() {
        let state: [u8; 744] = cipher_hex(LIVE_STATE).try_into().unwrap();
        let counter: [u8; 16] = cipher_hex(&LIVE_KEYSTREAM[..32]).try_into().unwrap();
        let mut out = [0u8; 16];
        block::block_transform(&state, &mut out);
        assert_eq!(out, counter);

        let mut c = Cipher::from_state(state, counter);
        let mut data = patterned_input(80);
        c.decrypt(0, &mut data).unwrap();
        let ks = cipher_hex(LIVE_KEYSTREAM);
        let expected: Vec<u8> = patterned_input(80)
            .into_iter()
            .zip(ks.iter())
            .map(|(a, b)| a ^ b)
            .collect();
        assert_eq!(data, expected);
        assert_eq!(c.current_block, 4);
    }

    #[test]
    fn cipher_transform_boundary() {
        let state: [u8; 744] = cipher_hex(LIVE_STATE).try_into().unwrap();
        let counter: [u8; 16] = cipher_hex(&LIVE_KEYSTREAM[..32]).try_into().unwrap();
        let mut c = Cipher::from_state(state, counter);
        let mut scratch = [0u8; 16];
        for step in 0..=62061u64 {
            c.decrypt(step * 16, &mut scratch).unwrap();
        }
        let seeked = ciphervm::seek_cipher_state(&state, 62061).unwrap();
        assert_eq!(c.state, seeked);
        assert_eq!(c.state[13], 0x92);
    }

    #[test]
    fn aligned_chunks_match_whole() {
        let response = cipher_hex(REFERENCE_RESPONSE);
        let mut engine = PlayPlayEngine::new().unwrap();
        let key = engine.derive(&response).unwrap();
        let original: Vec<u8> = (0..512).map(|i| ((i * 37 + 11) & 0xff) as u8).collect();

        let mut whole_cipher = Cipher::from_key(&key).unwrap();
        let mut whole = original.clone();
        whole_cipher.decrypt(0, &mut whole).unwrap();

        let mut chunk_cipher = Cipher::from_key(&key).unwrap();
        let mut chunks = original.clone();
        for offset in (0..chunks.len()).step_by(16) {
            chunk_cipher
                .decrypt(offset as u64, &mut chunks[offset..offset + 16])
                .unwrap();
        }
        assert_eq!(chunks, whole);
    }

    #[test]
    fn small_forward_skips_and_bounds_checks() {
        let response = cipher_hex(REFERENCE_RESPONSE);
        let mut engine = PlayPlayEngine::new().unwrap();
        let key = engine.derive(&response).unwrap();
        let total = 20_000usize;
        let original: Vec<u8> = (0..total).map(|i| ((i * 19 + 5) & 0xff) as u8).collect();

        let mut seq = Cipher::from_key(&key).unwrap();
        let mut whole = original.clone();
        seq.decrypt(0, &mut whole).unwrap();

        // Forward skips by 1, 10, 100, and 1000 blocks from offset 0.
        for delta in [1u64, 10, 100, 1000] {
            let mut c = Cipher::from_key(&key).unwrap();
            let start = (delta * 16) as usize;
            let end = start + 48;
            let mut buf = original[start..end].to_vec();
            c.decrypt(start as u64, &mut buf).unwrap();
            assert_eq!(buf, whole[start..end], "forward skip delta={delta}");
        }

        // Backward seek matches whole.
        let mut c = Cipher::from_key(&key).unwrap();
        let mut tail = original[16_000..16_064].to_vec();
        c.decrypt(16_000, &mut tail).unwrap();
        let mut back = original[16..80].to_vec();
        c.decrypt(16, &mut back).unwrap();
        assert_eq!(back, whole[16..80]);

        // Forward skip crossing the 62,061 rollover boundary matches seek_cipher_state.
        let state: [u8; 744] = cipher_hex(LIVE_STATE).try_into().unwrap();
        let counter: [u8; 16] = cipher_hex(&LIVE_KEYSTREAM[..32]).try_into().unwrap();
        let mut cross = Cipher::from_state(state, counter);
        let mut tmp = [0u8; 16];
        cross.decrypt(62_000 * 16, &mut tmp).unwrap();
        cross.decrypt(62_065 * 16, &mut tmp).unwrap();
        let seeked = ciphervm::seek_cipher_state(&state, 62_065).unwrap();
        assert_eq!(cross.state, seeked);
        assert_eq!(cross.state[13], 0x92);

        // Offset beyond 32-bit block index is rejected.
        assert!(c.decrypt((1u64 << 32) * 16, &mut tmp).is_err());
        assert!(ciphervm::seek_cipher_state(&state, 1u64 << 32).is_err());
    }

    #[test]
    fn validate_license_variants() {
        let normal = cipher_hex("0a1014f2da22259bec7c2bd1aa4e3d70c5011204b8c1648f");
        let swapped = cipher_hex("1204b8c1648f0a1014f2da22259bec7c2bd1aa4e3d70c501");
        assert!(validate_license(&normal).is_ok());
        assert!(validate_license(&swapped).is_ok());
        for bad in [
            vec![0u8; 23],
            vec![0u8; 24],
            cipher_hex("0a0f14f2da22259bec7c2bd1aa4e3d70c5011204b8c1648f"),
            cipher_hex("0a1014f2da22259bec7c2bd1aa4e3d70c5011205b8c1648ff"),
            cipher_hex("0a1014f2da22259bec7c2bd1aa4e3d70c5010a1014f2da22259bec7c2bd1aa4e"),
            cipher_hex("080000000000000000000000000000000000000000000000"),
        ] {
            assert!(validate_license(&bad).is_err(), "expected error for {bad:?}");
        }
    }
}
