//! Stateful PlayPlay stream cipher context (port of SpotiRip-Lossless `cipher.go`).

use super::block::{block_transform_cached, round_keys};
use super::ciphervm;

const MAX_FAST_FORWARD_BLOCKS: u64 = 4096;

#[derive(Clone)]
pub(crate) struct Cipher {
    pub(crate) initial: [u8; 744],
    pub(crate) state: [u8; 744],
    pub(crate) keys: [u32; 52],
    pub(crate) counter: [u8; 16],
    pub(crate) current_block: u64,
}

impl Cipher {
    pub(crate) fn from_key(key: &[u8; 28]) -> Result<Self, String> {
        let state = ciphervm::derive_cipher_state(key)?;
        let keys = round_keys(&state);
        let mut counter = [0u8; 16];
        block_transform_cached(&state, &keys, &mut counter);
        Ok(Self {
            initial: state,
            state,
            keys,
            counter,
            current_block: 0,
        })
    }

    #[cfg(test)]
    pub(crate) fn from_state(state: [u8; 744], counter: [u8; 16]) -> Self {
        let keys = round_keys(&state);
        Self {
            initial: state,
            state,
            keys,
            counter,
            current_block: 0,
        }
    }

    fn refresh_keys(&mut self) {
        self.keys = round_keys(&self.state);
    }

    /// Advances the stream state by one 16-byte block without running the block transform.
    /// Returns `true` when the block counter rolled over and the extended transform ran.
    #[inline]
    fn advance(&mut self) -> Result<bool, String> {
        let old = i16::from_le_bytes(self.state[736..738].try_into().unwrap());
        let reseeded = old == 0;
        if reseeded {
            self.state = ciphervm::transform_cipher_state(&self.state)?;
        }
        self.state[736..738].copy_from_slice(&(old.wrapping_sub(1) as u16).to_le_bytes());
        self.state[15] = self.state[0xe0 + self.state[15] as usize];
        if (old as i8) == 0 {
            self.state[14] = self.state[0x1e0 + self.state[14] as usize];
        }
        Ok(reseeded)
    }

    #[inline]
    fn next_block(&mut self) -> Result<(), String> {
        if self.advance()? {
            self.refresh_keys();
        }
        block_transform_cached(&self.state, &self.keys, &mut self.counter);
        self.current_block = self.current_block.wrapping_add(1);
        Ok(())
    }

    fn seek(&mut self, block: u64) -> Result<(), String> {
        if block > u32::MAX as u64 {
            return Err("PlayPlay block index is out of range".into());
        }
        if block > self.current_block && block - self.current_block <= MAX_FAST_FORWARD_BLOCKS {
            let steps = block - self.current_block;
            let mut reseeded = false;
            for _ in 0..steps {
                if self.advance()? {
                    reseeded = true;
                }
            }
            if reseeded {
                self.refresh_keys();
            }
            block_transform_cached(&self.state, &self.keys, &mut self.counter);
            self.current_block = block;
            return Ok(());
        }
        self.state = ciphervm::seek_cipher_state(&self.initial, block)?;
        self.refresh_keys();
        block_transform_cached(&self.state, &self.keys, &mut self.counter);
        self.current_block = block;
        Ok(())
    }

    pub(crate) fn decrypt(&mut self, offset: u64, data: &mut [u8]) -> Result<(), String> {
        if data.is_empty() {
            return Ok(());
        }
        let block = offset >> 4;
        if block != self.current_block {
            if block > u32::MAX as u64 {
                return Err("PlayPlay block index is out of range".into());
            }
            if self.current_block.checked_add(1) == Some(block) {
                self.next_block()?;
            } else {
                self.seek(block)?;
            }
        }
        let mut position = (offset & 15) as usize;
        let mut pos = 0usize;
        while pos < data.len() {
            if position == 0 && data.len() - pos >= 16 {
                let k0 = u64::from_le_bytes(self.counter[0..8].try_into().unwrap());
                let k1 = u64::from_le_bytes(self.counter[8..16].try_into().unwrap());
                let d0 = u64::from_le_bytes(data[pos..pos + 8].try_into().unwrap()) ^ k0;
                let d1 = u64::from_le_bytes(data[pos + 8..pos + 16].try_into().unwrap()) ^ k1;
                data[pos..pos + 8].copy_from_slice(&d0.to_le_bytes());
                data[pos + 8..pos + 16].copy_from_slice(&d1.to_le_bytes());
                pos += 16;
                if pos < data.len() {
                    self.next_block()?;
                }
            } else {
                let available = 16 - position;
                let count = available.min(data.len() - pos);
                for i in 0..count {
                    data[pos + i] ^= self.counter[position + i];
                }
                pos += count;
                position = 0;
                if pos < data.len() {
                    self.next_block()?;
                }
            }
        }
        Ok(())
    }
}
