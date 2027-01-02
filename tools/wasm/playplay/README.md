## PlayPlay engine reimplementation

The PlayPlay WASM cartridge tool is a reimplementation of the PlayPlay clean-room analysis of the Spotify Linux client 1.3.12.2781, originally performed by [SpotiRip-Lossless](https:// github.com/mcbabel/SpotiRip-Lossless) (`internal/spotifyclean`, CC BY-NC-SA 4.0). It contains no Spotify executable code, is not a derivative work, and is meant to be used for interoperability with the user's Spotify account. For more information, see the [NOTICE.md](src/playplay/data/NOTICE.md) file.

This reimplementation is designed to work better within wisp's WebAssembly environment, and it is intended to be used within the wisp Spotify audio cartridge.

It is important to note that this specific folder (`tools/wasm/playplay`) is therefore licensed under the same terms as the original SpotiRip-Lossless project (CC BY-NC-SA 4.0), and NOT under wisp's GPLv3 license.