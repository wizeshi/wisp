# Third-Party Notices

The first-party Dart and Kotlin source code in `wisp_ytdlp_manager` is licensed under the **GNU General Public License v3.0 or later** (`GPL-3.0-or-later`). See the repository root `LICENSE.md` for full terms.

## Bundled Android ARM64 Node.js Runtime

This package bundles a prebuilt ARM64 Node.js runtime used as a JavaScript runtime for `yt-dlp` on Android:

- `android/src/main/jniLibs/arm64-v8a/libnode_exec.so`
- `android/src/main/assets/node-bin/arm64-v8a/node-libs.zip.so`

These binaries were sourced from prebuilt **Termux** Android packages (build recipes available at <https://github.com/termux/termux-packages>). They remain under their respective upstream open-source licenses:

| Component | Bundled Artifact | License |
| --- | --- | --- |
| **Node.js** (includes V8) | `libnode_exec.so` | MIT License (V8: BSD-3-Clause) |
| **OpenSSL 3** | `libcrypto.so.3`, `libssl.so.3` | Apache License 2.0 |
| **ICU 78.3** | `libicudata.so.78.3`, `libicui18n.so.78.3`, `libicuuc.so.78.3` | Unicode-3.0 / ICU License |
| **c-ares** | `libcares.so` | MIT License |
| **SQLite 3.52.0** | `libsqlite3.so.3.52.0` | Public Domain |
| **zlib 1.3.1** | `libz.so.1.3.1` | Zlib License |
| **LLVM libc++** | `libc++_shared.so` | Apache License 2.0 WITH LLVM-exception |
| **Android Bionic Runtime** | `libc.so`, `libm.so`, `libdl.so` | BSD-3-Clause / Apache License 2.0 |

## Runtime-Downloaded Tools

On desktop platforms, this package downloads `yt-dlp` (<https://github.com/yt-dlp/yt-dlp>, Unlicense) and Node.js (<https://nodejs.org/>, MIT) directly from their official release channels into the user's application support directory; those binaries are not bundled inside this repository.
