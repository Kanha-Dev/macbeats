# Mac Beats 1.43 — 1.41 behavior with setup improvements

This build restores the 1.41 renderer, animation timing, Lyric Mode placement and transitions, and browser playback-control logic. The 1.42 runtime changes are removed.

Only these setup changes remain:

- A readable Chrome extension folder path, Copy path, Open folder, and clear Load unpacked instructions.
- Fresh preferences use Perimeter Orbit lighting and Black paint. Existing saved choices are kept.
- Setup offers Black paint, Match style, or Choose later, with wallpaper previews.

The visible extension folder is `~/Library/Application Support/Mac Beats/Extension`. Internal application and native-host identifiers remain unchanged to preserve existing preferences and permissions. The bridge has version 0.4.4 so the reverted playback scripts can be reloaded as an update.

The installer and source transfer remain separate: the installer has no personal data or development source; the private complete transfer includes the explicitly exported settings backup. This local build is ad hoc signed, not Apple-notarized.
