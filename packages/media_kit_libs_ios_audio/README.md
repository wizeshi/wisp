> **Temporary wisp override:** This package overrides `media_kit_libs_ios_audio` `1.1.4` to pull a patched `libmpv-darwin-build` (`v0.7.4-sim-audiounit`) with `-Daudiounit=enabled` for `iossimulator`, pending upstream PR [media-kit/libmpv-darwin-build#60](https://github.com/media-kit/libmpv-darwin-build/pull/60). Remove this override and its entry in root `pubspec.yaml` once released upstream.

# [package:media_kit_libs_ios_audio](https://github.com/media-kit/media-kit)

[![](https://img.shields.io/discord/1079685977523617792?color=33cd57&label=Discord&logo=discord&logoColor=discord)](https://discord.gg/h7qf2R9n57) [![Github Actions](https://github.com/media-kit/media-kit/actions/workflows/ci.yml/badge.svg)](https://github.com/media-kit/media-kit/actions/workflows/ci.yml)

iOS package providing audio native libraries for [`package:media_kit`](https://github.com/media-kit/media-kit).

Visit [media-kit/libmpv-darwin-build@`main`](https://github.com/media-kit/libmpv-darwin-build/tree/main) for descriptive details.

Thanks to [Julien Muret](https://github.com/birros) for libmpv & FFmpeg builds for iOS.

## License

Copyright © 2022, Hitesh Kumar Saini <<saini123hitesh@gmail.com>>

This project & the work under this repository is governed by MIT license that can be found in the [LICENSE](./LICENSE) file.
