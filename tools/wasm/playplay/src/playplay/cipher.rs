//! Stateful PlayPlay stream cipher context (port of SpotiRip-Lossless `cipher.go`).

use super::block::block_transform;
use super::ciphervm;

#[derive(Clone)]
pub(crate) struct Cipher {
    pub(crate) initial: [u8; 744],
    pub(crate) state: [u8; 744],
    pub(crate) counter: [u8; 16],
    pub(crate) current_block: u64,
}

impl Cipher {
    pub(crate) fn from_key(key: &[u8; 28]) -> Result<Self, String> {
        let state = ciphervm::derive_cipher_state(key)?;
        let mut counter = [0u8; 16];
        block_transform(&state, &mut counter);
        Ok(Self {
            initial: state,
            state,
            counter,
            current_block: 0,
        })
    }

    #[cfg(test)]
    pub(crate) fn from_state(state: [u8; 744], counter: [u8; 16]) -> Self {
        Self {
            initial: state,
            state,
            counter,
            current_block: 0,
        }
    }

    fn advance(&mut self) -> Result<(), String> {
        let old = i16::from_le_bytes(self.state[736..738].try_into().unwrap());
        if old == 0 {
            self.state = ciphervm::transform_cipher_state(&self.state)?;
        }
        self.state[736..738].copy_from_slice(&(old.wrapping_sub(1) as u16).to_le_bytes());
        self.state[15] = self.state[0xe0 + self.state[15] as usize];
        if (old as i8) == 0 {
            self.state[14] = self.state[0x1e0 + self.state[14] as usize];
        }
        Ok(())
    }

    pub(crate) fn decrypt(&mut self, offset: u64, data: &mut [u8]) -> Result<(), String> {
        if data.is_empty() {
            return Ok(());
        }
        let block = offset >> 4;
        if block != self.current_block {
            self.state = ciphervm::seek_cipher_state(&self.initial, block)?;
            block_transform(&self.state, &mut self.counter);
            self.current_block = block;
        }
        let mut position = (offset & 15) as usize;
        let mut pos = 0usize;
        while pos < data.len() {
            let available = 16 - position;
            let count = available.min(data.len() - pos);
            for i in 0..count {
                data[pos + i] ^= self.counter[position + i];
            }
            pos += count;
            position = 0;
            if count == available {
                self.advance()?;
                block_transform(&self.state, &mut self.counter);
                self.current_block = self.current_block.wrapping_add(1);
            }
        }
        Ok(())
    }
}
