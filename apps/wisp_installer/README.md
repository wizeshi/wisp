# wisp_installer

This is a simple installer for [wisp](https://github.com/wizeshi/wisp), the Open, Fast & Unified music player.
It manages all dependencies for the normal functioning of the app, as well as setting up optional components.

To be specific, it installs the core app, as well as the following optional components:
- YouTube Engines
    - [YT-DLP](https://github.com/yt-dlp/yt-dlp) & [Node.JS](https://nodejs.org/en/)
    - [NewPipeStreamExtractor](https://github.com/wizeshi/NewPipeStreamExtractor) & [JDK 21](https://www.oracle.com/java/technologies/javase/jdk21-archive-downloads.html)

## Compiling
### macOS
Run `scripts/macos/setup.sh` once, then run `scripts/macos/build_installer.sh` to build `apps/wisp_app`, `apps/wisp_installer`, embed `wisp.app`, ad-hoc sign it, and archive it into `dist/release/wisp_macos_arm64.zip` (on Apple Silicon).

### Windows
Run `scripts/windows/setup.ps1` once to install build dependencies (including the 7-Zip SFX module and `rcedit`), then run `scripts/windows/build_installer.ps1` to build `apps/wisp_app`, `apps/wisp_installer`, and pack them into the self-extracting executable `dist/release/wisp_windows_x64.exe`.