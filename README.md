# Mac Beats — complete project

Latest Mac build: [Selected installer](MacApp/Release/Mac-Beats-1.56.0-universal2.dmg).


- **MacApp/**: macOS app, native Xcode project, Chrome bridge, resources and build/validation tools. The selected installer is in `MacApp/Release/` when included.
- **iPhoneApp/**: iPhone/iPad app and embedded Live Activity Xcode project, complete local lyric core and Spotify SDK. See its README for signing and service setup.

Copy this entire folder safely to another Mac. Each app has a file-hash manifest;
source and dependency files are covered by the verified manifests. There
are no references to the old working repository needed at runtime. Build output,
compiler caches and historical experiments are excluded.

See the [1.56 release notes](MacApp/docs/releases/mac-beats-1.56.md) for the
Safari playback, simpler music preferences and foreground clock/player layers.

The iPhone/iPad project still requires its first full native Xcode build,
signing and physical-device validation. A successful Mac build is not an iOS
device test. Native YouTube Music is unsupported on iOS in this version.

Browser profiles and system permission grants are never copied. See each app's
README before installing.

Made by  
github:kanha-dev

`MacApp/PersonalData/` may contain a private migration backup on the working Mac.
It is excluded from Git and must be transferred separately; keep it private.
