# Mac Beats 1.42

Focused improvements for setting up another Mac:

- Chrome setup displays the full, selectable extension folder path, with Copy and Open Folder actions and instructions for Chrome’s Go to Folder shortcut. Chrome is located by its bundle identifier, including installations outside /Applications.
- New preferences start with Perimeter Orbit lighting and Black paint. Setup offers Black paint, matching wallpapers to lyric style, or choosing later. Saved preferences remain intact.
- Lyric Mode retains the complete safe area below the clock while lifting the lyric focus toward its normal lock-screen position. Font size and user-defined normal lock-screen regions are preserved.
- Animation time now follows elapsed monotonic seconds when frames are missed, rather than slowing the sequence on a slower display or computer. Refresh rates still follow display support and macOS scheduling; hardware determines achievable frame rate.
- YouTube Music next/previous controls use standard media-session actions when available, with visible enabled player buttons as fallback. Responsive hidden controls no longer block the usable button. The same button fallback is improved for Spotify and Apple Music web.

The embedded Chrome bridge is 0.4.3. Existing installations must reload the extension in chrome://extensions and refresh open music-player tabs after updating. New installations follow Setup once.

Validation includes focused native setup/layout/timing checks, the full browser-extension test set, a release build, universal architecture packaging, and signed copy-out verification. The other Mac’s observed controls and smoothness still require testing on that hardware. This is a local ad hoc signed build, not an Apple-notarized public release.
