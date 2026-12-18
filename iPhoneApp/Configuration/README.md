# iOS target configuration

The iPhone/iPad app and embedded WidgetKit extension target iOS 17 or later.
The shared **Mac Beats Mobile** scheme builds the app and extension dependency.
The app links two relative local packages: `Packages/MacBeatsCore` and the
vendored official SDK at `Vendor/SpotifyiOS`. No desktop repository or remote
Swift package is needed. The extension links neither providers nor Spotify.

The Swift 6 toolchain builds the UI targets in Swift 5 language mode; the shared
core package uses Swift 6. Both targets include `ToggleLyricModeIntent.swift`.
The intent changes ActivityKit content in the existing locked presentation;
it does not force iOS to enlarge a normal Lock Screen card or open the app.

The app declares an Apple Music permission explanation, Live Activities,
`macbeats://` links, the separate `macbeats-spotify://callback` route, Spotify app
discovery, an original opaque 1024px icon and a normal launch screen. Its audio
background mode is for actual app-owned Apple Music playback only. It grants
no background right to Spotify or the SystemMusicPlayer observer. Required API
privacy declarations cover local elapsed time and the app's own preferences.

Automatic signing has no invented `DEVELOPMENT_TEAM`. Select your team on both
targets on the destination Mac. MusicKit must be enabled for the app identifier
under Apple App Services. There is no
`com.apple.developer.musickit` entitlement to paste into a signing file.
No App Group, private entitlement, CarPlay target, APNs backend, account,
provisioning profile or certificate is bundled.

`generate-project.py` deterministically writes the project, scheme and plists.
It discovers `App`, `Shared` and `UI` Swift files, then adds an explicit activity
source allow-list. It is not a build phase. Regeneration resets personal signing
changes; use it only for intentional development updates.

From this Mobile folder run `python3 Tools/check-project.py`. After changing
signing/bundle IDs intentionally, add `--configured`. On the external Xcode Mac,
`bash Tools/validate-xcode.sh` performs actual unsigned iOS SDK builds and writes
logs. Parser/configuration checks and the Mac preview do not substitute for
those builds, real signing or iPhone/iPad Live Activity testing.

See [Transfer and test](../TRANSFER-AND-TEST.md) for the complete steps and
remaining service/background limitations.
