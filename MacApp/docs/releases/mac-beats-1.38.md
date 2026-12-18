# Mac Beats 1.38 — finalized scenes

## Final lyric artwork

| Lyric style | Final artwork |
|---|---|
| Naruto | Current |
| Haikyuu | Current |
| Fullmetal Alchemist | Current |
| Spider-Verse | Current |
| Blue Lock | Current identity, improved perspective pitch, puzzle drift/tilt and football pulse |
| Punk Rocker / Superman | Dawn of Hope, cape flutter, traveling light, cloud drift and window glow |

Dawn’s skyline and animated windows keep a clear footer, with their full stroke footprint checked across 15 canvas sizes and shapes.

The alternative artwork choices, gallery, choice state and renderer selection plumbing are removed. Fonts and style formatting are retained. Old choice metadata is retired with a bounded migration that preserves custom-image bookmarks and unknown fields.

![Final short-time motion](../assets/release-1.38/final-art-motion.png)

[Blue Lock motion](../assets/release-1.38/blue-lock.mp4) · [Dawn of Hope motion](../assets/release-1.38/dawn-of-hope.mp4)

## Complementary wallpapers

Native style-scene wallpapers use quiet pigment and peripheral atmosphere rather than repeating the lyric artwork. Feathered clear zones protect the lyric center, clock and player. Matching automatic clocks and explicit clock choices remain available.

The picker is ordered **Recommended → Style scenes → Plain paint → Theme paint → Album & solid → Imported folders**. Style scenes follow the lyric-style order. Imports retain their stable file/folder identities.

![Matching full scenes](../assets/release-1.38/matching-scenes.png)

## Code and release polish

Native previews now live outside the navigation shell, and display-sharing controls have their own small module. Preview and clock-gallery timers invalidate on deallocation. Shared monitor settings, music integrations, source ranking and writing modes are retained. Lyric Mode reflows around the actual clock/player while its wallpaper and backing canvas stay full-screen; a spring keeps expansion, hiding and clock moves continuous. Ordinary desktop/lock lyric regions stay unchanged.

Paused, buffering, ad and stale playback now explain why the compact player cannot expand; disabled clicks preserve its saved size. Normal controls return on resume.

Fresh bundle assembly and exact current-source resource checks prevent retired bridge/paint files from surviving a rebuild. Maintained setup and transfer guides now survive clean staging. Historical releases/design trials are archived outside the source project; regeneration references are retained.

See [validation](../VALIDATION.md), [architecture](../ARCHITECTURE.md), [shipping scope](../SHIP-READINESS.md) and [asset provenance](../design/ARTWORK-PROVENANCE.md) for exact checks and remaining device/distribution limits.

Made by  
github:kanha-dev
