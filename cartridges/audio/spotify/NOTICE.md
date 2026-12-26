# PlayPlay clean-room resources

`program.bin.gz`, `initial-memory.bin.gz`, and `imports.inc` are semantic
P-code resources and metadata, and `ciphervm-init-program.bin.gz`,
`ciphervm-init-image.bin.gz`, `ciphervm-seek-program.bin.gz`,
`ciphervm-seek-image.bin.gz`, and `ciphervm-transform.bin.gz` are reduced
cipher-VM resources from
[SpotiRip-Lossless](https://github.com/mcbabel/SpotiRip-Lossless)
(`internal/spotifyclean`, CC BY-NC-SA 4.0). They were produced by
clean-room analysis of the Spotify Linux client 1.3.12.2781 and contain no
Spotify executable code. `tables.bin` and the block-transform/reduced cipher-VM
Rust ports derive from the same project's Spotify 1.3.12.2781 analysis.

They are used here for interoperability with the user's own Spotify account.
For commercial redistribution, replace these resources with equivalents
generated from a licensed/clean source or observe CC BY-NC-SA 4.0 terms.
