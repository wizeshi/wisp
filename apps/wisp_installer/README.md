# wisp_installer

This is a simple installer for [wisp](https://github.com/wizeshi/wisp), the Open, Fast & Unified music player.
It manages all dependencies for the normal functioning of the app, as well as setting up optional components.

To be specific, it installs the core app, as well as the following optional components:
- YouTube Engines
    - [YT-DLP](https://github.com/yt-dlp/yt-dlp) & [Node.JS](https://nodejs.org/en/)
    - [NewPipeStreamExtractor](https://github.com/wizeshi/NewPipeStreamExtractor) & [JDK 21](https://www.oracle.com/java/technologies/javase/jdk21-archive-downloads.html)

## Compiling
### macOS
Compiling for macOS is simple. Just run ```flutter build macos``` and the resulting .app file is ready to execute.

### Windows
Run `scripts/windows/setup.ps1` once to install build dependencies (including the 7-Zip SFX module and `rcedit`), then run `scripts/windows/build_installer.ps1` to build `apps/wisp_app`, `apps/wisp_installer`, and pack them into the self-extracting executable `dist/wisp_installer-windows.exe`.