# Mac Beats 1.45 — lyric rests, album wallpaper and Wave Perimeter

- **Album artwork wallpaper:** a prominent current-cover card in Lyric Mode →
  Wallpapers, for the lock screen and individual displays. The cover fills the
  screen under a dark readability wash and crossfades when artwork changes.
- **Inactive lyrics during musical gaps:** the completed sentence stays visible
  with no active word. Intro sections and unavailable lyrics use music symbols
  within the selected style. New cues resume normal highlighting. Pause, ads,
  stale/disconnected playback and track changes retain their clearing behavior.
- **Naruto line motion:** removes duplicated position smoothing and uses one
  continuous spring. Measured 95% settling falls from 608 ms to 267 ms, retaining
  the same final layout, fonts, glyph curves and Retina scale.
- **Wave Perimeter:** a separate continuous, thicker glowing rim with stronger
  waves, a bright ridge, soft halo and local beat response. Perimeter Orbit is
  retained. Idle and No Animation are removed from the choices; legacy saved
  selections fall back to Perimeter Orbit.

Previous Lyric Mode vertical-focus and setup/default fixes remain. No additional
permission is required. Native rendering measurements and deterministic tests
are separate from physical compositor frame rate; see [validation](../VALIDATION.md).
