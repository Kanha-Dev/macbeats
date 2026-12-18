# Mac Beats for macOS

This folder includes the complete native Mac app, Chrome bridge, source,
wallpapers, validation fixtures, and `MacBeats.xcodeproj`. It requires macOS 15+.
The existing bundle and support identifiers preserve settings and imports.

Closing the window or pressing Command-Q keeps Mac Beats in the menu bar, with
desktop/Lock Screen lyrics and music detection active. Reopen it from the menu
bar; the editor reopens in a normal window even if it was previously full screen. **Quit Mac Beats Completely** (Option-Command-Q) stops all functionality.
The coordinator requests 2 Hz polling while idle and 30 Hz while active. Visual
clocks request 120 Hz on supported 120 Hz screens, compatible rates on faster
screens, and the available rate on slower displays. Player sample arrival and
actual display delivery remain separate and may adapt to macOS policy.

## Install

Open the DMG in `Release/`, drag Mac Beats into Applications, and open Setup.
Chrome requires the one-time extension setup shown inside the app. Setup displays the full folder path with Copy/Open Folder actions; in Chrome’s Load unpacked picker, use ⌘⇧G and paste that path. Fresh preferences use Perimeter Orbit and Black paint, with a setup choice to match wallpapers to the lyric style or choose later. Setup shows actual wallpaper previews. The folder to load in Chrome is `~/Library/Application Support/Mac Beats/Extension`; existing verified installations at the legacy path remain supported. Automation
and optional audio access must be approved on each Mac; permissions do not move
with source files. Local distribution builds are not Apple-notarized.

## Safari

Safari connects directly through local macOS Automation; it does not use the
Chrome extension. Open Settings → Music apps → Safari, or the Setup assistant.
Open Safari, click Allow, then follow the displayed Safari developer-setting
steps for **Allow JavaScript from Apple Events**. Song detection and controls do
not request access in the background. This Safari option also applies to other
applications you separately authorize to automate Safari.

YouTube Music’s Safari Lyrics tab supports the same Mac Beats styles and
Original/Latin controls. Spotify and Apple Music web supply playback to the Mac
lyrics/lighting. The adapter discovers open tab URLs to identify the three
supported HTTPS music sites; it processes no unrelated page contents or history.
Polling runs on a serial worker; the actual page media clock drives native
interpolation. Safari’s own autoplay/site policy may require playing a song in
the page once. See [Safari setup and scope](docs/SAFARI.md).

Settings → Music apps now has four service cards: Automatic, Apple Music,
YouTube Music and Spotify. Choosing a service reveals App / Safari / Chrome.
YouTube Music has no supported native Mac app in this build. A preferred route
wins only while playing; another active source can take over when it stops.
Per-service route choices are remembered.

## Build

Building requires a Swift 6 toolchain with the macOS 26 SDK or later, plus
Python 3.11 or later. The newer SDK declares Liquid Glass; the compiled app still
targets macOS 15+ and uses native material fallback before macOS 26. The full test
suite also requires Node.js. These developer tools are not needed to run the app.

Open `MacBeats.xcodeproj` with full Xcode, or run these commands from **MacApp/** with Apple Command Line Tools:

```sh
zsh scripts/build-app.sh
python3 scripts/test-project.py --full
```

Both source targets and all assets are local. The Chrome host is embedded with
the app. No original Verci app, license, development account, token, or external
Swift package is needed. Read the project's configuration notes for signing.
The three themed display fonts and their OFL notices are bundled locally in
`Resources/ThemeFonts`; they are licensed alternatives, not official franchise fonts.

## Full-screen display scenes

Use Now Playing → Your Scene → Lyric Mode. With multiple monitors, choose the
screen; start others independently. Settings → Displays opens each screen's
saved style, wallpaper, clock, palette, typography and player/light settings.
Choose Same on all displays to share appearance; Independent restores individual
setups. Lyric Mode → Wallpapers supplies three complementary scenes per category and custom images/folders. Match wallpaper to lyric style follows your category selections. Automatic
clocks follow the actual lyric style; choosing a fixed wallpaper does not change
the clock’s matching style.
Blue Lock keeps Fracture’s scattered puzzles. Punk Rocker keeps Original Hope with a red cape. Each has one final artwork; fonts and text layouts remain
independent of wallpaper selection. The wallpaper picker groups recommendations,
Style Wallpapers, album/solid canvases and imported images. Open Style Wallpapers
→ Original for all 14 preserved paint images, alongside the lyric-style categories.
The same song and word clock drive every screen. Exit returns that display to
normal Mac work; the menu bar can exit all scenes. Pause fades the scene while
keeping controls available. Profiles stay saved for disconnected displays;
full-screen sessions do not start automatically on app launch.

Beneath the artist, the player metadata places the actual lyric provider and timing
category beside the music app name. Click that source row for exact/estimated
word counts, line or text-only timing, supplied/local Latin-letter conversion and
recording/text differences. Details stay inside the existing card, including its
compact size; restore hidden controls to see the row.
“Exact” identifies supplied word timestamps, not an independent measurement of
the recording's audio alignment.

Lyric Mode → Wallpapers also offers **Album artwork** directly, with a current
cover thumbnail. It follows the playing song, fills the canvas and keeps lyrics
readable under a dark overlay. Each display can choose it independently.
During musical gaps, the final word keeps its highlighted style and layout for
two seconds of song time after its cue ends. Each style then has its own finite
transition into music icons. Returning
lyrics are visible immediately while the icons retire, so the animation does not
delay the source cue. Reduced Motion suppresses expressive movement.
The next timed lyric resumes immediately. Intro sections or unavailable lyrics
use music symbols in the chosen style.
The YouTube Music browser overlay uses the same two-second final-word hold in bridge
0.4.8. Untimed lyric text remains visible without this cutoff.
Paused/stopped lock-screen playback still fades out. Lights offers Perimeter Orbit, Wave Perimeter, Comet Trail, Plasma Storm,
Ember Wake, Music Sync and Default. Wave keeps Surge, Comet keeps Meteor Rush,
Plasma keeps Arc and Ember keeps Flare. There are no alternative pattern selectors.
Wave paints a filled water ribbon that gathers and surges in eased chunks over
a dim quiet edge. Explicit Demo previews compare them without
starting music or audio capture. The fresh default remains Orbit. Blue Lock
keeps only Ego Strike; older saved alternatives resolve to that final treatment
while preserving the rest of each display profile.

Lights has its own color source: **Album artwork** (default), **Mac wallpaper**,
**Lyric Mode wallpaper**, or **Custom**. Mac wallpaper follows each monitor's
desktop image; Lyric Mode wallpaper follows that display's resolved canvas.
Procedural scenes use their authored palette and identify it as a scene palette.
Unavailable covers or images use the independent custom light colors, with a
visible fallback explanation. These choices do not change lyric text colors.

## Personal settings

The working Mac's settings and imported lyrics live in its Library, separately
from application source. Private migration backups are included only when explicitly selected. If
`PersonalData/` is present, keep it private and follow its restore instructions.
An existing installation's settings are retained when the app is updated.
System permissions must be approved independently on another Mac.

Read [Ship readiness](docs/SHIP-READINESS.md) and [Releasing](docs/RELEASING.md)
for the verified scope and remaining public-distribution work.

Made by  
github:kanha-dev

## Private migration backup

If `PersonalData/` exists in your local working copy, it contains explicitly
exported preferences, lyric imports and custom images. It is excluded from Git
and is not present in a repository clone. Transfer it separately and keep it
private. On the destination Mac, quit the app completely, then run
`python3 scripts/transfer-personal-data.py --restore PersonalData`. Setup
permissions must be granted again.
