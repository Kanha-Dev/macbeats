# Mac Beats for iPhone and iPad — transfer and device test

This folder is a self-contained **Xcode source project**, not an installed or
device-verified iOS release. Copy the whole folder, or unzip the supplied archive,
onto the Mac that has full Xcode. No file from the Mac Beats desktop repository is
needed. The local lyric core and the official Spotify SDK are included.

## What is available

| Feature | Implementation / important boundary |
| --- | --- |
| Foreground lyrics | Native SwiftUI app with Simple, Visual and Constellation styles; source/estimated timing labels |
| Apple Music | Follow the separate Music app in the foreground, or search and play actual Apple Music audio inside Mac Beats for supported background playback; MusicKit setup and eligible subscription required for catalog playback |
| Spotify | Official iOS App Remote integration after developer app registration and explicit user connection; Spotify app required; foreground connection |
| Native YouTube Music app | **No supported public playback observer. Not connected.** There is no hidden permission that enables it |
| Normal iPhone/iPad Lock Screen | System-sized Live Activity lyric card; a Lyric Mode button switches the presentation inside that card |
| iPhone StandBy | System-managed full-display activity while charging, landscape and stationary; the same button changes its lyric presentation |
| Open full app | Separate optional full-screen app canvas, with normal iOS authentication |
| CarPlay | Not included |

The Lock Screen button does not force a normal portrait card into full-screen
mode or bypass authentication. iOS decides action availability, StandBy size,
animation and update scheduling. A Live Activity is an activity card, not a
notification with arbitrary drawing privileges. It does not request alert/push
notification access merely to start a local activity.

## 1. Check the transferred folder

On the destination Mac, use Terminal in this folder:

```sh
python3 Tools/verify-transfer.py
python3 Tools/check-project.py
bash Tools/check-core.sh
```

The manifest verifies the original transfer. Run it **before** editing Xcode
signing or source files; later changes will correctly produce hash differences.
The core checks need a Swift 6 toolchain. They do not compile iOS-only APIs.

## 2. Compile with the real iOS SDK

Use a current full Xcode with the iOS SDK (Xcode 16 or later, Swift 6 or later).
Install its iOS platform support when prompted. In Xcode Settings → Locations,
choose that Xcode for Command Line Tools. Then run:

```sh
bash Tools/validate-xcode.sh
```

This lists the actual targets, runs the portable checks, then builds both the
generic iOS Simulator and generic iOS device destinations **without signing**.
It writes logs and `Validation/RESULT.txt`. The source Mac did not have full
Xcode; the iOS-only ActivityKit, AppIntents, MusicKit and Spotify branches still
require this build. If either build fails, preserve the complete `.log` file.
A generic SDK build is not a Simulator run or physical-device test.

## 3. Configure signing and install

1. Open `MacBeatsMobile.xcodeproj` — not a desktop Mac Beats project.
2. Select the **Mac Beats Mobile** scheme.
3. Add your Apple account in Xcode Settings → Accounts.
4. Select **both** targets (Mac Beats Mobile and MacBeatsLiveActivity). In
   Signing & Capabilities choose your team and leave Automatically manage signing
   enabled. No account, team, certificate or provisioning profile is bundled.
5. Choose unique bundle IDs if Xcode says these defaults are unavailable. Keep
   the extension ID prefixed by the app ID, for example
   `your.identifier.macbeats` and `your.identifier.macbeats.activity`.
6. Enable **MusicKit** under **App Services** for the app's registered App ID in
   the Apple Developer account. There is no
   `com.apple.developer.musickit` entitlement to invent or paste into this app.
   Access depends on your team/account's capability eligibility; a Personal Team
   is not assumed to provide every MusicKit/provisioning capability.
7. Connect the iPhone or iPad by cable, trust the Mac, enable Developer Mode on
   the device if iOS asks, and select that device as the run destination.
8. Press **Run**. Authorize the developer profile on the device only if iOS
   requests it. Repeat with iPad to check its actual layout and Live Activity.

After changing team/bundle IDs, the source-configuration checker accepts those
intentional changes with:

```sh
bash Tools/validate-xcode.sh --configured
```

A paid Apple Developer team may be needed for the desired service capabilities
and distribution. Xcode's current signing errors are the authority for your
account. A free development install is time-limited; this is not TestFlight or
App Store distribution.

## 4. Connect music

**Apple Music:** Open Connections & setup. **Follow the Music app** asks for
Music access, then observes/control its current recording while Mac Beats is
open. For ongoing locked testing, enter a song/artist in the Apple Music search
field and tap a search result. Approve Music access when asked. This plays real
Apple Music audio **inside Mac Beats**, can replace other playback, and uses
the supported background-audio lifecycle for that playback. Confirm the title,
artist, progress, timing label and words match the recording. This mode does
not keep Spotify, the separate Music app observer or other services alive.
No native Apple lyric stream is extracted: matching lyrics come from the shared
catalog engine.

**Spotify:** Install and sign in to Spotify on the device. Register your own
app in the Spotify Developer Dashboard and copy its **Client ID** into Mac Beats
setup. In the Dashboard app settings add **iOS** support for your signed app's
bundle ID and register the exact redirect URI `macbeats-spotify://callback`.
Add your test Spotify account in the developer app's user/access management.
No client secret belongs in the iPhone app. Use **Connect Spotify — may resume
music** and authorize the official Spotify handoff. This can resume the last
Spotify song. Developer app access, account and current SDK rules apply; new
development-mode apps currently require the owner's Premium account and limit
test users. Spotify must supply fresh player state; the app does not infer native
playback from track names or screenshots. The official SDK disconnects when
Mac Beats is inactive, so this build cannot provide ongoing locked Spotify
lyrics. The Client ID is stored locally; the SDK token stays in memory and
Disconnect clears it. This integration is for device
evaluation; check Spotify's current synchronized-lyrics policy before release.

Official setup references: [Spotify iOS getting started](https://developer.spotify.com/documentation/ios/getting-started),
[Spotify lifecycle](https://developer.spotify.com/documentation/ios/concepts/application-lifecycle),
and [development-mode rules](https://developer.spotify.com/documentation/web-api/concepts/quota-modes).

**YouTube Music:** The native app cannot be universally observed with Apple's
or Google's supported public APIs. This build labels that limitation. It does
not pretend a demo, manually entered track or Apple Music clock is YouTube
Music playback. A separate companion relay or a distinct authorized in-app
player would be another project, not a switch in this source folder.

## 5. Test the real Lock Screen

1. Play a supported, connected song. Start a Live Activity explicitly in Mac
   Beats. Enable Live Activities for the app in iOS Settings if disabled.
2. Lock the device. Verify the compact card shows the correct current song and
   honest timing status. Tap **Lyric view**, then **Compact**, without using the
   separate Open app link. iOS may require authentication for an action.
3. Pause, resume, seek, change track and stop. Confirm old words do not continue
   claiming fresh sync. If a source disconnects or the app is suspended, the
   stale/paused state must be visible. Spotify, the demo and following the
   separate Music app deliberately become stale when Mac Beats stops observing;
   ongoing locked-update testing must use Apple Music played inside Mac Beats.
4. On iPhone, enable StandBy in Settings, charge it, place it landscape and
   stationary, then expand the activity in StandBy. Verify its full-display
   presentation and Lyric Mode control. StandBy is not an iPad full-screen API.
5. Open the app separately and test all styles, portrait, landscape, iPad split
   view, large text and Reduce Motion. The original silent demo can check layout
   when no account is available; it does not verify real music synchronization.

## Background and release limits

This is a prepared device-test project. **Continuous, accurate word-by-word
updates while locked are not promised for every service.** Foreground Apple
Music/SystemMusicPlayer observation and Spotify App Remote can stop receiving
samples after suspension. App-owned Apple Music audio has a different supported
lifecycle, but needs real device verification. ActivityKit does not independently
fetch music state or run an unlimited animation engine. The snapshot is bounded
and expires rather than presenting stale lyrics as live.

Before calling the app release-ready, pass real iPhone and iPad builds,
provisioning, account authorization, interrupted playback, network loss,
background/locked playback, ActivityKit dismissal, StandBy, accessibility and
energy checks. These cannot be replaced by the Mac preview or source tests.

## Files and reconfiguration

`Configuration/generate-project.py` deterministically regenerates the project
and plists. It is a development tool, not a required build phase. Do not run it
after personal signing changes unless you intend to restore the defaults.
`Packages/MacBeatsCore/SourceManifest.json` verifies the included production
engine copies; its desktop provenance paths are metadata, not dependencies.
`Vendor/SpotifyiOS` includes the SDK and its license/provenance. No external
Swift package download is required to open the iOS targets.

Made by  
github:kanha-dev
