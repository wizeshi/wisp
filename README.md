# wisp - The open, fast & unified music player

wisp is a Flutter-based music player, with modular support for multiple music services.

## Features

* Easy to use UI, with styles to ensure you feel right at home, no matter the service you're coming from. 
* Great, essentially native, performance
* Multiple self-updating YouTube audio extractors, if you can't use another service. They are: Metrolist's InnerTubeX, NewPipeExtractor, YT-DLP, YouTubeKit and YoutubeExplodeDart. 
* Modular source support. Currently, you can build cartridges using JS for Authentication, and Lyrics and Metadata extraction. These here are official and have direct developer support:
    * Deezer - Audio
    * BetterLyrics - Lyrics
    * Listenbrainz - Scrobbling
    * LRCLib - Lyrics
    * Qobuz - Audio
    * SoundCloud - Audio
    * SpicyLyrics - Auth, Lyrics
    * Spotify - Auth, Audio, Lyrics, Handoff, Metadata & Scrobbling
* Cache support for everything, guaranteeing full offline support.

If you want support for any other sources, you can add them yourself, or ask nicely!

## Installation

The app is currently distributed and maintained for Windows (x64), macOS (Apple Silicon), Linux (x64), Android (ARM64) & iOS.
Other architectures are either not tested yet, or fully unsupported.

To install the app, just grab a corresponding file from the "Releases" tab to the side!
If you are confused about what "x64" or "ARM" mean, don't worry.
If you're on mobile or on a Mac (2021+), you're most likely on ARM64. Everyone else is probably on x64.

For iOS users, you need to sideload the app using a tool like SideStore, AltStore or Sideloadly. You can also use Xcode to build the app yourself, but this is a bit more complicated.

## Roadmap

Currently, wisp is missing a lot of features that I'm working on.
If you want to know what's coming or want to help out, check the list [here](https://github.com/wizeshi/wisp/blob/main/docs/en/ROADMAP.md)

## FAQ
#### Why does this exist? Aren't there already services like Spotube?
I mean yes, but not really. Most of these services are limited due to a variety of reasons. Some have been hit with DMCA takedowns, which limits their functionality, some have been stuck in development hell, some just support a single service, and others don't have the features I like. So, to avoid these issues, I decided to make my own music player, which avoids all of this by being modular.

#### Is this ready?
It's not fully ready yet, but a lot of it is already there. You can already use it, but expect some bugs and missing features. If you want to help out, check the [Roadmap](https://github.com/wizeshi/wisp/blob/main/docs/en/ROADMAP.md)

## Acknowledgements
There's a lot of free software out there which I was inspired by or used as reference when developing wisp. Here's a couple of them:
YT-DLP, librespot, Spotube, Meld, NewPipeExtractor, YouTube.js

Special thanks to SpotiRip-Lossless for their incredible work on Spotify's DRM, and Rustify for their API reverse engineering work!

## Contributing

Want to make your own cartridge? Check out the spec [here](https://github.com/wizeshi/wisp/blob/main/cartridges/README.md)

If you wanna contribute to the app itself, check [this](https://github.com/wizeshi/wisp/blob/main/docs/en/CONTRIBUTE.md) out

## License

The wisp repository contains a mix of code and resources, some of which do not pertain to wisp itself. 
In this repository, the main app, the installer and all packages named "wisp_*" are licensed under the GPLv3-or-later license, which makes them Free Software.
All other code and resources are licensed under their respective licenses, which should be accessible in each folder's `LICENSE`, `LICENSE.md`, or `NOTICE.md` file:
- Branding, CA certificates, fonts, and third-party asset notices: [packages/wisp_assets/NOTICE.md](packages/wisp_assets/NOTICE.md)
- Bundled Android Node.js runtime notices: [packages/wisp_ytdlp_manager/NOTICE.md](packages/wisp_ytdlp_manager/NOTICE.md)
- Spotify PlayPlay clean-room notices: [cartridges/audio/spotify/NOTICE.md](cartridges/audio/spotify/NOTICE.md) and [tools/wasm/playplay/src/playplay/data/NOTICE.md](tools/wasm/playplay/src/playplay/data/NOTICE.md)

You may study, redistribute and modify the software itself, as long as you comply with the license terms. 
You cannot reuse and/or redistribute the official "wisp" branding and assets. 
Third-party service names, logos, and icons are trademarks of their respective owners and do not imply endorsement or affiliation with wisp.
If you need to use any part of the wisp codebase in your project, and the licenses are incompatible, don't hesitate to reach out to me by opening an issue.
Lastly, license changes are not retroactive. For more information, see [LICENSE.md](LICENSE.md)