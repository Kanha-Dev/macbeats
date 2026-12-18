# Mac Beats 1.41 — smoother scenes, bounded background work

## Wallpaper navigation

Open **Lock Screen → Lyric Mode → Wallpapers → Style wallpapers → Original**.
The 14 existing paints sit alongside the lyric-style categories. Category
selection, custom folders, fixed wallpapers and automatic style matching remain
available without a separate Original collection.

## Rendering and lifetime

- Exact word-width caching removes repeated measurement while the viewport
  moves. Fractional row layout and typography stay intact.
- Classic scenes coalesce geometry changes onto their running display clock.
  First paint, stopped clocks, external previews and explicit snapshots still
  update immediately.
- Per-texture old/new clip unions avoid copying empty pixels while clearing
  every retired word. A new texture is initialized in full; busy uploads retain
  the previous complete frame.
- Canonical high-density symbol masks stop repeated AppKit rasterization at
  fractional sizes. Compact alpha storage preserves tested composed output;
  canonical icon contour antialiasing differs slightly from the old runtime.
  Text pixels, geometry and reference rendering are preserved.
- Hidden and paused previews stop sampling. Dormant Lyric Mode avoids eager
  wallpaper preparation, and unused raster resources retire after GPU readers.
- The Chrome helper drains native-message temporaries instead of retaining them
  while its connection stays open.

The supported refresh policy remains 120 Hz on 120 Hz hardware. Actual callback
delivery and compositor presentation depend on macOS and workload. Visual's
measured callback cost improved substantially; Fisheye still has occasional
callbacks above the 8.33 ms budget. This is not a guarantee of continuous
120 fps for every style and wallpaper.

## Playback controls

Seeking and immediately pressing Play now queues both gestures instead of
overwriting the unseen seek. Requests are bounded, acknowledged and scoped to
the current track, page and native host session. Stale work expires across sleep
or reconnect. Controls targeting an earlier song are cancelled, rather than
being replayed on another recording. Native Spotify and Music routing is
unchanged.

## Measured resource use

Twenty-second samples on this M4 Pro, 24 GiB Mac, using its single built-in
3456×2234 display. CPU 100% means one logical core. Values below are for the app;
Chrome, the music client and WindowServer are excluded.

| State | Mean CPU | Median resident RAM | Median memory footprint |
|---|---:|---:|---:|
| Background, paused after use | 1.4% | 174 MiB | 300 MiB |
| Background playback, perimeter light and audio sync | 20.5% | 198 MiB | 463 MiB |
| Full-screen Punk Rocker, Black paint, Brush clock | 18.2% | 232 MiB | 432 MiB |

The separate Chrome helper used roughly 0.7–1.2% of one core, 9 MiB resident RAM
and 4 MiB footprint. Footprint also accounts for compressed memory and charged
graphics allocations; it is distinct from resident RAM. Style, visible text,
displays, cache warm-up and lighting change these results. The inactive app's
first cold sample was smaller than its warmed state; the table uses the warmed
state rather than implying the cold figure is a permanent limit.

The Universal2 download is **50.6 MB**; the installed app is **59.0 MB**
(decimal file sizes). It contains both Apple silicon and Intel binaries, targets
macOS 15+, and needs no developer tools to run. Current active support data is
about 1.5 MB, including the lyric cache and unpacked Chrome bridge; retired app
backups and development archives are additional and excluded from that figure.

See [validation](../VALIDATION.md), [cleanup](../CLEANUP.md),
[shipping scope](../SHIP-READINESS.md) and [release requirements](../RELEASING.md).

Made by  
github:kanha-dev
