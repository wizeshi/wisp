// Copyright © 2026 wizeshi

import 'package:flutter/foundation.dart';

bool _registered = false;

/// Registers wisp's GPL-3.0-or-later legal notice and non-Dart third-party
/// component licenses with Flutter's [LicenseRegistry].
///
/// Safe to call multiple times; registration happens at most once per isolate.
void registerWispThirdPartyLicenses() {
  if (_registered) return;
  _registered = true;

  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['wisp'], _wispGplNotice);
    yield const LicenseEntryWithLineBreaks(['Google Sans'], _googleSansOfl);
    yield const LicenseEntryWithLineBreaks([
      'Mozilla CA Root Certificates (cacert.pem)',
    ], _mozillaCaNotice);
    yield const LicenseEntryWithLineBreaks([
      'Rustify (pre-relicense MIT portions)',
    ], _rustifyMitNotice);
    yield const LicenseEntryWithLineBreaks([
      'librespot (shannon-0.2.0)',
    ], _librespotMitNotice);
    yield const LicenseEntryWithLineBreaks([
      'SpotiRip-Lossless (PlayPlay resources)',
    ], _spotiripNotice);
    yield const LicenseEntryWithLineBreaks([
      'Android Node.js Runtime (Termux)',
    ], _androidNodeNotice);
    yield const LicenseEntryWithLineBreaks([
      'libmpv & FFmpeg',
    ], _libmpvFfmpegNotice);
    yield const LicenseEntryWithLineBreaks([
      'NewPipeExtractor, InnerTubeX & youtubedl-android',
    ], _androidYouTubeExtractorsNotice);
  });
}

const String _wispGplNotice = '''
wisp - Copyright © 2026 wizeshi

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU General Public License as published by
the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
GNU General Public License for more details.

Full license text: https://github.com/wizeshi/wisp/blob/main/LICENSE.md

Official "wisp" branding, logos, and application icons are excluded from
the GPL-3.0-or-later code license (all rights reserved by wizeshi).
''';

const String _googleSansOfl = '''
Copyright 2022 The Google Sans Flex Project Authors (github.com/googlefonts/googlesans-flex)

This Font Software is licensed under the SIL Open Font License, Version 1.1.
This license is copied below, and is also available with a FAQ at:
https://openfontlicense.org


-----------------------------------------------------------
SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007
-----------------------------------------------------------

PREAMBLE
The goals of the Open Font License (OFL) are to stimulate worldwide
development of collaborative font projects, to support the font creation
efforts of academic and linguistic communities, and to provide a free and
open framework in which fonts may be shared and improved in partnership
with others.

The OFL allows the licensed fonts to be used, studied, modified and
redistributed freely as long as they are not sold by themselves. The
fonts, including any derivative works, can be bundled, embedded, 
redistributed and/or sold with any software provided that any reserved
names are not used by derivative works. The fonts and derivatives,
however, cannot be released under any other type of license. The
requirement for fonts to remain under this license does not apply
to any document created using the fonts or their derivatives.

DEFINITIONS
"Font Software" refers to the set of files released by the Copyright
Holder(s) under this license and clearly marked as such. This may
include source files, build scripts and documentation.

"Reserved Font Name" refers to any names specified as such after the
copyright statement(s).

"Original Version" refers to the collection of Font Software components as
distributed by the Copyright Holder(s).

"Modified Version" refers to any derivative made by adding to, deleting,
or substituting -- in part or in whole -- any of the components of the
Original Version, by changing formats or by porting the Font Software to a
new environment.

"Author" refers to any designer, engineer, programmer, technical
writer or other person who contributed to the Font Software.

PERMISSION & CONDITIONS
Permission is hereby granted, free of charge, to any person obtaining
a copy of the Font Software, to use, study, copy, merge, embed, modify,
redistribute, and sell modified and unmodified copies of the Font
Software, subject to the following conditions:

1) Neither the Font Software nor any of its individual components,
in Original or Modified Versions, may be sold by itself.

2) Original or Modified Versions of the Font Software may be bundled,
redistributed and/or sold with any software, provided that each copy
contains the above copyright notice and this license. These can be
included either as stand-alone text files, human-readable headers or
in the appropriate machine-readable metadata fields within text or
binary files as long as those fields can be easily viewed by the user.

3) No Modified Version of the Font Software may use the Reserved Font
Name(s) unless explicit written permission is granted by the corresponding
Copyright Holder. This restriction only applies to the primary font name as
presented to the users.

4) The name(s) of the Copyright Holder(s) or the Author(s) of the Font
Software shall not be used to promote, endorse or advertise any
Modified Version, except to acknowledge the contribution(s) of the
Copyright Holder(s) and the Author(s) or with their explicit written
permission.

5) The Font Software, modified or unmodified, in part or in whole,
must be distributed entirely under this license, and must not be
distributed under any other license. The requirement for fonts to
remain under this license does not apply to any document created
using the Font Software.

TERMINATION
This license becomes null and void if any of the above conditions are
not met.

DISCLAIMER
THE FONT SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO ANY WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT
OF COPYRIGHT, PATENT, TRADEMARK, OR OTHER RIGHT. IN NO EVENT SHALL THE
COPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
INCLUDING ANY GENERAL, SPECIAL, INDIRECT, INCIDENTAL, OR CONSEQUENTIAL
DAMAGES, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF THE USE OR INABILITY TO USE THE FONT SOFTWARE OR FROM
OTHER DEALINGS IN THE FONT SOFTWARE.
''';

const String _mozillaCaNotice = '''
Bundle of X.509 CA Root Certificates extracted from Mozilla's NSS certdata.txt.
Source: https://curl.se/docs/caextract.html
Upstream: https://raw.githubusercontent.com/mozilla-firefox/firefox/refs/heads/release/security/nss/lib/ckfw/builtins/certdata.txt

Licensed under the Mozilla Public License 2.0 (MPL-2.0):
https://mozilla.org/MPL/2.0/
''';

const String _rustifyMitNotice = '''
Used by official Spotify cartridges (handoff/spotify, metadata/spotify,
scrobbling/spotify) adapted from Davidonchik/rustify prior to Rustify's
subsequent license migration, while those portions were MIT-licensed.

MIT License

Copyright (c) 2026 Rustify contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
''';

const String _librespotMitNotice = '''
Used by the official auth/spotify cartridge for its pure-JavaScript port of
librespot's shannon-0.2.0 stream cipher.

The MIT License (MIT)

Copyright (c) 2015 Paul Lietar

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
''';

const String _spotiripNotice = '''
Used by the optional Spotify audio cartridge (cartridges/audio/spotify) and
tools/wasm/playplay.

Clean-room PlayPlay resources and Rust/WASM ports derived from
SpotiRip-Lossless (https://github.com/mcbabel/SpotiRip-Lossless,
internal/spotifyclean), licensed under Creative Commons Attribution-
NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0).

https://creativecommons.org/licenses/by-nc-sa/4.0/

These components are governed by CC BY-NC-SA 4.0 and are NOT licensed under
wisp's GPL-3.0-or-later license.
''';

const String _androidNodeNotice = '''
Prebuilt Android ARM64 Node.js runtime bundled in wisp_ytdlp_manager for
yt-dlp JavaScript execution. Sourced from Termux Android packages
(https://github.com/termux/termux-packages).

Included components and upstream licenses:
- Node.js (MIT License; includes V8 under BSD-3-Clause)
- OpenSSL 3 (libcrypto.so.3, libssl.so.3 - Apache License 2.0)
- ICU 78.3 (libicudata, libicui18n, libicuuc - Unicode-3.0 / ICU License)
- c-ares (libcares.so - MIT License)
- SQLite 3.52.0 (libsqlite3.so - Public Domain)
- zlib 1.3.1 (libz.so.1.3.1 - Zlib License)
- LLVM libc++ (libc++_shared.so - Apache License 2.0 WITH LLVM-exception)
- Android Bionic Runtime (libc.so, libm.so, libdl.so - BSD-3-Clause / Apache-2.0)

See packages/wisp_ytdlp_manager/NOTICE.md for details.
''';

const String _libmpvFfmpegNotice = '''
Audio playback in wisp uses libmpv and FFmpeg via media_kit.
These libraries are distributed under the GNU General Public License (GPL) /
GNU Lesser General Public License (LGPL) depending on build configuration.

Upstream source code:
- mpv: https://github.com/mpv-player/mpv
- FFmpeg: https://github.com/FFmpeg/FFmpeg
- media_kit iOS/macOS builds: https://github.com/media-kit/libmpv-darwin-build
''';

const String _androidYouTubeExtractorsNotice = '''
Android builds integrate the following GPL-3.0 YouTube extractor libraries:
- NewPipeExtractor (https://github.com/TeamNewPipe/NewPipeExtractor) - GPL-3.0
- InnerTubeX (https://github.com/MetrolistGroup/innertubex) - GPL-3.0
- youtubedl-android (https://github.com/yausername/youtubedl-android) - GPL-3.0

See each upstream repository for full license text and source code.
''';
