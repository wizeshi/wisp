##  Contribute

Well, I doubt you really want to contribute, but here it goes:

### DIRECTIONS

This repository is divided into three sections: ```apps```, ```cartridges``` & ```packages```.

Apps are the actual executable you can run, so the wisp app itself, and its installer.

Packages are supplementary functions used in the app, usually ones that need native interfacing (though not necessary). This is done to not overcomplicate things in the apps themselves, therefore improving the debugging experience.

Cartridges are part of the app's modularity, providing ways for the app to fetch data to display it to you. They have two major benefits: they allow for easy expansion (through third-party cartridges) and they provide a way to keep the app's functionality stable without having to constantly update the app itself. They're used for authentication, metadata, lyrics and audio. The app itself does recommend officially made cartridges, and it only hard-codes some (those being for YouTube), so you can make your own and use them. Details for making your own cartridges are in the Cartridge folder [README](../../cartridges/README.md).

The following instructions are for building the entire project. You'll most likely never have to know each individual package's dependencies, but it shouldn't be hard to do so, since they are made with minimal dependency requirements. 

### REQUIREMENTS
#### MULTI-PLATFORM

1. Install [Flutter](https://docs.flutter.dev/install) (I recommend using VS Code)

#### LINUX

2. Install libmpv:
    - Fedora/RHEL/CentOS: ```sudo dnf install mpv-devel```
    - Debian/Ubuntu/Mint: ```sudo apt install libmpv-dev``` 
    - Arch-based: ```sudo pacman -S mpv```

3. Install WPEwebkit (and deps):
    - Fedora/RHEL/CentOS: 
        - Add the COPR repo: ```dnf copr enable philn/wpewebkit```
        - ```sudo dnf install wpewebkit wpewebkit-devel```
    - Debian/Ubuntu/Mint: ```sudo apt install libwpewebkit libwpewebkit-dev```
    - Arch-based: ```no clue```

4. Ensure no dependencies clash:
    One of the most common errors is WPEwebkit upgrading libinput, which requires Lua 5.4. Lua 5.4 is not compatible with the app, since it uses mpv (and the guys there hate it). Therefore, you'll have to downgrade libinput. On Fedora, it is done like so: ```sudo dnf downgrade libinput```. The version you get should be around 1.29 or so.

5. Enabling software rendering:
    One of the dependencies of the app is flutter_inappwebview, and their Linux implementation is in a very early stage of development, but it works okay. But when using it, any webview areas are black screens. So for now, you'll always have to start the app with this in your environment variables (usually prepend it to the launch command): ```LIBGL_ALWAYS_SOFTWARE=1```
    Note: this is only on Linux. All other platforms' implementations are decently mature and don't have this problem. [Here](https://github.com/pichillilorenzo/flutter_inappwebview/issues/2778) is the issue where this behaviour is documented and tracked. 

#### WINDOWS

For Windows, there's not really much you need to do yourself. Just run the setup powershell script in scripts/windows, and it'll install everything needed. Then run `scripts/windows/build_installer.ps1` to build `dist/release/wisp_windows_x64.exe`.

If, for some reason, you can't or it won't work, here's the dependency list:
- NuGet
- VS BuildTools, with "Desktop development with C++" + "MSVC v142" + "C++ ATL" (use the checkmarks!)
- 7-Zip SFX tools & rcedit (downloaded automatically by scripts/windows/setup.ps1)

#### MACOS & IOS

On macOS, install Xcode from the App Store (plus `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`), Homebrew, and Flutter, then run:
- `scripts/macos/setup.sh` - verifies Xcode/Flutter, installs `git-lfs` and `cocoapods`, pulls Git LFS Discord SDK native binaries, and runs `flutter pub get`.
- `scripts/macos/build_app.sh` - builds `apps/wisp_app` for macOS release and stages `dist/macos/app/wisp.app`.
- `scripts/macos/build_installer.sh` - builds `apps/wisp_installer`, embeds `wisp.app` into `Contents/Resources/wisp.app`, ad-hoc signs it, and archives it into `dist/release/wisp_macos_arm64.zip` on Apple Silicon (pass `--dmg` if you explicitly want a DMG).
- `scripts/macos/build_ios.sh --simulator` - installs iOS pods and builds `apps/wisp_app` for the iOS Simulator.
- `scripts/macos/build_ios.sh --ipa` - builds `apps/wisp_app` for iOS release (unsigned by default) and packages `dist/release/wisp_ios_arm64.ipa`.

Signing note for free personal Apple accounts:
- Local development uses `CODE_SIGN_STYLE = Automatic` with your personal Apple team in Xcode.
- Restricted entitlements such as `com.apple.developer.networking.multicast` (iOS 14+ UDP broadcast for LAN Connect) require a paid Apple Developer Program account and are intentionally omitted from `apps/wisp_app/ios/` so free accounts can sign and run locally.

#### ANDROID

To build the Android ARM64 release APK into `dist/release/wisp_android_arm64.apk`:
- Windows: `scripts/android/build_apk.ps1`
- macOS / Linux: `scripts/android/build_apk.sh`

Both scripts accept optional `--build-name`/`-BuildName`, `--build-number`/`-BuildNumber`, and `--bump-build`/`-BumpBuild` flags.

### Do's and Don'ts

This project has a little list of rules you should follow, starting with some more abstract ones:
1. You are allowed and encouraged to use AI (moreso what they call Agentic Engineering nowadays), though all PRs or commits should be reviewed by a human, because since a machine cannot be held accountable, the human must take responsibility.
2. Don't do unnecessary stuff. Anything you do in relation to the project should not base itself on politics or discrimination. This also applies to everything, from PRs to interacting with users about the project. Of course, this is moot if the topic at hand directly influences the project.

Now let's get to the more technical ones: 
3. Try to add logging, but not too much. You don't need to log every single thing happening in the app, but you also wanna be able to see what's erroring without too much change in the logs. 
4. On the same train, prefer properly labeling the logs you add. For example for a file called example.dart, in the cartridges/metadata folder, the logs should look like "[Metadata/Example]" or "[Cartridges/Metadata/Example]". Try to keep it two layers (so the former), unless there is already a decently unrelated log on another file. For reference, try searching the codebase for "[Metadata/", since it should show you some examples.
5. Try to reuse code, but also not too much. For example, if you're implementing a screen that uses song rows, prefer using existing song row widgets instead of remaking your own. But if you're implementing a screen that uses a very specific layout of song rows, and there is no existing widget that has that layout, then it's better to make a new one instead of trying to reuse an existing one and shoehorning it into the new layout.

### Contributor License Grant

By submitting a pull request or other contribution to wisp, you represent that you have the right to submit the contribution and you grant the project maintainer (`wizeshi`) a perpetual, worldwide, non-exclusive, royalty-free, irrevocable license to use, copy, modify, redistribute, and relicense your contribution under any license (including GPL-3.0-or-later, MIT, or another license chosen in the future). You retain copyright in your own contribution.

P.S.: deeply sorry for the legalese, but I gotta cover my ass.