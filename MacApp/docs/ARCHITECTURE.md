# Mac Beats architecture

## Scope and identities

The root contains two independent, self-contained projects: MacApp and iPhoneApp. This release changes the Mac app. Legacy executable/bundle/support identifiers intentionally preserve installed settings, Chrome messaging and user data; the product and native project are Mac Beats.

The Mac target has no external Swift package dependency. AppKit/SwiftUI provide UI, Core Graphics/Core Animation/Metal provide rendering, Apple Events provide native-player control, and local Core Audio taps provide optional beat analysis. Source assets and licenses travel with the project.

The rim uses one Metal renderer. Wave resolves to Surge, Comet to Meteor Rush,
Plasma to Arc and Ember to Flare before reaching live, preview or static-thumbnail
drawing. Retired pattern preference keys are removed while unknown dictionary
entries are preserved. There is no version gallery or settings setter. Wave's
integrated travel phase passes through a positive periodic easing curve, while
the filled surface and reflections use continuous spatial fields on the same
clock. Other light families retain their existing motion paths.

## Playback to pixels

```mermaid
flowchart LR
  Web[Chrome bridge] --> Router[MusicPlaybackRouter]
  Safari[Safari AppleEvents adapter] --> Router
  Native[Spotify / Music readers] --> Router
  Router --> Coordinator[PlaybackCoordinator]
  Coordinator --> Sources[LyricsProvider and source policy]
  Sources --> Coordinator
  Clock[Display-linked visual clock] --> Render
  Coordinator --> Live[LiveLyricsPresentation]
  Coordinator --> Overlay[OverlayController per display]
  Live --> UI[Settings previews]
  Overlay --> Render[LyricRenderer / native scene / Metal]
  Overlay --> Mode[Wallpaper, clock, player, lights]
```

The selected player supplies metadata, position, rate and playing state. Lyrics are matched once through the existing source policy; actual versus estimated timing is retained in source reports. Presentation samples that shared timeline, rather than each monitor fetching or advancing its own lyrics. Chrome extension JavaScript and the local host remain separate from native app drawing. Safari reuses the page probes through a queue-confined AppleEvents adapter and a separate bounded page transport.

## Safari and service preferences

SafariMusicPlayers owns a serial engine/backend boundary, 2 Hz admission and
exact page/document/media/session command routing. The browser’s media clock is
sampled at its source and interpolated by existing native display clocks. Passive
polling never launches Safari or asks for permission. Explicit Setup requests
Automation; Safari’s separate JavaScript developer setting remains user-owned.

Only supported HTTPS music origins are injected. The adapter enumerates current
tab URLs to identify those origins, without reading unrelated page contents or
history. Safari has dedicated native YouTube cue/preference files; only the
selected matching YTM page receives the existing browser publication. Finite
command confirmation never retries a skip with a new identity. Offline page
preferences expire rather than appearing fresh after reconnect.

The four service cards map into the existing endpoint preference. Per-service
route memory preserves legacy saved endpoints; Automatic and paused fallback
remain router behavior. Native apps, Safari and Chrome have distinct IDs and
labels even when the service/track ID is shared. This is Mac AppleEvents, not an
iOS Safari Web Extension; see [platform/setup scope](SAFARI.md).

## Ownership

| Module | Responsibility |
|---|---|
| SafariMusicPlayers | Safari permission/status, scoped page probes, real media clock, guarded controls and separate browser transport |
| PlaybackCoordinator | Player selection, provider requests, shared lyric clock, process-local fullscreen sessions |
| AppSettings / DisplayTopology | Sanitized persistent appearance, stable display identity, shared versus independent profiles |
| OverlayController | One surface per canonical display, routing, native controls and lock/unlocked visibility |
| LockModeTransition / ImmersiveSceneLayout | Finite continuous mode/control/viewport motion and UI clearance across screen sizes |
| MacBeatsLockControls | Fixed-envelope player toolbar, effective lyric source/accuracy badge and in-card provenance details |
| LyricRenderer / ConstellationRenderer / RuntimeMetalView | Native-resolution glyphs, style composition and display-cadence sampling |
| LyricBackdropArtwork / LyricBackdropScene | Final Blue Lock Fracture/Punk Original art, cached geometry and exact masks, one retained bank; no alternative state |
| LyricSceneWallpaper / MacBeatsLyricModeView | Three environments per category, bounded asynchronous image cache, matching clocks, full-display background and feathered quiet zones |
| MacBeatsWindow | Navigation shell and view model |
| MacBeatsSettingsPreviews / MacBeatsModePreview | Native preview geometry, visibility, sampling and teardown outside the navigation file |
| MacBeatsDisplaySettingsSharing / DisplayLyricModeSettings | Shared appearance controls and per-display editors |
| MacBeatsAppearanceGalleries / WallpaperLibrary | Categorized native choices, file/folder scope, bounded thumbnail work and clock previews |
| MacBeatsAppThemeTransition | Bounded Retina shell crossfade; live preview holes, forwarded input, finite cleanup |
| MacBeatsApplicationLifecycle / StatusMenu | Window hiding versus complete quit, menu-bar actions and background lifetime |

App themes affect app chrome. Lyric styles, colors, wallpaper and clock settings remain separate. Four accepted Current looks remain unchanged. Blue Lock retains Fracture, and Punk Rocker retains Original Hope with a red cape. Choice metadata is narrowly retired; typography and layout are preserved. Wallpaper designs are a separate category preference.

## Displays and transitions

Each physical UUID owns an independent DisplayLyricModeProfile. Shared mode copies one selected appearance into a separate template; it never overwrites independent profiles. Unlinking restores those profiles. Sessions remain independent and do not auto-start after relaunch. Disconnected settings persist; unavailable screen actions do not silently jump to another display.

The backing renderer and wallpaper stay full-display. Immersive screens reflow lyrics around actual clock/player targets, with a retained viewport spring on the existing finite transition clock. Typeface, timing and style functions remain unchanged. Pausing retains the retiring endpoint while the scene fades; hidden/collapsed controls and resizing are handled without an extra permanent clock.

`LyricFocusReference` carries ordinary, preferred and safe rectangles through
that existing transition. A style's active vertical focus starts at the ordinary
position and settles at the saved lock-screen position, clamped for UI clearance.
Manual display scenes supply the saved lock-screen area separately from their
initial full-canvas viewport. Focus references survive an empty first cue; only
text and text-attached ornaments move, not the wallpaper or illustration root.

Naruto uses the original nonzero-fill CoreText glyph curves with a distinct,
bounded cache namespace. Resolved color probes invalidate its palette cache;
fixed motif paths are reused while their transforms continue to animate.

`LyricRenderState.isCueEndHold` is a presentation-only endpoint hold. After a
real cue ends, its last word stays highlighted in the same layout for two song
seconds, then changes directly to the style music symbols. A new cue wins
immediately. Source-active diagnostics remain false during this hold, while
rendering uses `hasPresentedCue` to retain emphasis. The source-preview sampler
and display-linked renderer share `presentingTimedLyrics`; no timer or lyric
timestamps are added. Intro/no-timeline states use music symbols. The original
timeline stays in `sourceState`, so a renderer can recover at the first real cue.
Pause, ads and expired playback retain their secure-surface retirement rules.
The browser protocol applies the same two-second endpoint hold; untimed text
bypasses the cutoff.

At a word-to-symbol boundary, a finite style-specific presentation handoff
retains outgoing typography while the live artwork continues. Native vector
styles retain glyph layers; classic raster styles retain one bounded image.
Visual progress uses the monotonic display clock, independently of playback rate.
Returning source words remain visible immediately while notes retire. The
browser uses one bounded text/edge bank and the same named style recipes.
Ordinary word changes, hold entry and source timestamps do not trigger this
handoff. Reduced Motion suppresses expressive movement.

The player source row beneath the artist combines the music route with the
cached display-effective provider and timing category. Click it for counts,
conversion, catalog-text differences and verification details inside the existing
card. No separate toolbar badge or child panel is created. Progress-only updates
reuse the summary; the source report remains distinct from playback metadata.

Naruto reserves stable measured advances and moves phrases through one row
spring. One original vector glyph fill replaces offset copies. Symmetric word
bounds preserve the local-zero pivot; each isolated Encore stroke carries its
own color alpha, avoiding oversized transparency groups. Background art keeps
continuous motion. No glyph-image cache or extra renderer dependency ships.

Blue Lock's hero becomes dominant on its source cue, including after a rest.
The active word and its footer keep their composition through the endpoint hold. Its
cached footer balances longer phrases into two brighter, larger rows. Football,
foot, trajectory and shadow occupy a separate height-aware bottom lane.

Embedded native typography advances on the parent lyric renderer's display
callback, after sampling source time and before computing artwork clearances.
Standalone native scenes retain their own link. External samples reject
duplicate/backward timestamps and use real elapsed time. Source packets under a
running parent link only change targets. A new style enters in its coherent
layout behind the existing dissolve; ordinary word and line changes retain their
positions and effect phases. AppKit layout reflows on actual size changes and
preserves in-flight motion while playing.

The moving Lyric Mode viewport fades whole context rows before their actual
glyph ink reaches an edge. Local ink bounds come from cached CoreText frame/line
geometry at configuration time, with a small antialias allowance; no bitmap
readback or scan runs in production. Active focus, font metrics and cache density
are preserved. Layout and visible cue ink use separate retained envelopes.

## Cleanup and safety boundaries

Preferences are outside source. The retired artwork migration removes only known choice metadata from bounded raw profile JSON, preserving bookmarks, nested/unknown fields and malformed payloads. No init presentation notification is emitted.

Previews, clock galleries, renderers and finite transitions release timers/work when stopped or deallocated. Native gallery async callbacks use selection/generation guards. Shared settings and visual changes do not send new playback commands or request new permissions.

The CLI builder assembles a fresh temporary bundle, verifies it, then publishes generated output. Packaging checks exact current resource names/bytes, architecture assembly, signatures and payload contents. Clean transfer preserves maintained guides and verifies copied source hashes. Public notarization, hardware and iOS compilation remain separate checks; see shipping status.

See [asset provenance](design/ARTWORK-PROVENANCE.md), [validation](VALIDATION.md), [release notes](releases/mac-beats-1.56.md) and [release requirements](RELEASING.md).

## Independent light colors

`LightColorSource` selects album artwork, each display's Mac wallpaper, its
resolved Lyric Mode wallpaper, or independent custom pigments. Existing custom
pigments are seeded once from the previous colors, preserving later edits.
Album artwork is the default. The policy does not alter lyric fonts or pigments.
Global lock scenes and independently active manual scenes resolve their own
wallpaper before light palette selection; authored scenes use their declared
accent/counter palette and label it explicitly.

`LightWallpaperPaletteCache` performs file metadata checks and ImageIO thumbnail
sampling off the main actor. It retains at most 32 URL entries with two concurrent
jobs; failed and busy requests remain eligible for later polling. File size is
limited to 128 MiB and source dimensions to 64 million pixels before thumbnail
decode. A 64-pixel thumbnail feeds a 40×40 sRGB histogram. Modification/identity
metadata refreshes on the existing coarse poll, while Space/display changes
invalidate desktop URL resolution. Cancellation generations reject late results;
an already-running detached decode may finish without publishing. Missing,
loading or unreadable artwork has an explicit custom-color fallback label.

## Main window reopening

The main editor keeps AppKit's titled, closable, miniaturizable and resizable
window. A menu-bar/Dock reopen requests a normal window: if a hidden full-screen
Space remains, the controller first exits it, then restores the standard window
buttons. Enter/exit callbacks own the transition gate, including close/reopen
races and failed transitions. This does not change the menu-bar background
lifetime or the separate manual Lyric Mode canvases.

## Wallpaper selection and presentation

`MacBeatsWallpaperStudio` edits a shared category library and a separate follow/manual policy for each surface or display. `AppSettings.resolveWallpaper` resolves the active style, preferred built-in design or bookmarked custom image before `PlaybackCoordinator` constructs the presentation. The resolved design travels through lock, unlocked display and preview paths. Folder category tags affect browsing only; choosing an image explicitly sets the category preference. Old profiles decode with optional new fields.

Manual mode shares up to two decoded CGImages within a 96 MiB cache. File metadata and first decode run on the image worker; request generations protect against stale completions. Clock formatting is keyed by minute, locale/time zone and style; glyph and symbol caches retain exact geometry and full resolution.

Album wallpaper uses the supplied cover's original CGImage with aspect-fill and
a composited dark wash. A canonical Core Animation transition crossfades new
cover pixels; unchanged packets reuse the existing image. No per-cover Core Image
blur or downsampled replacement is generated.

Original is the first category inside Style Wallpapers. It exposes the preserved
paint assets without adding a second top-level collection. Style-folder filtering
and untagging stay scoped to the selected category.

Never-visible Lyric Mode surfaces defer image/clock preparation. Outgoing content
survives fade reversal, then releases owned artwork and invalidates stale requests
at full retirement. Procedural paint fallback is lazy and retains at most two
images. The native scene wallpapers remain vector-backed.

## Display-aware visual cadence

`BeatsDisplayRefresh` owns the public NSScreen CADisplayLink policy and weak target relay. Active visuals request 120 Hz on 120 Hz hardware and a compatible hardware divisor at least 120 Hz on faster fixed-rate screens. Slower screens keep their available rate. Screen changes rebuild the link and reset cadence history. Explicit physical-screen overrides follow each overlay’s canonical display, including secure-space panels. Hidden, paused, closed and finite animations stop or pause their links. Actual delivery remains subject to macOS power, thermal and display policy.

Player/catalog polling remains separate. On timeline adoption the coordinator caches COW start/end arrays; a monotonic anchor, playback rate and timing offset let each renderer sample words at display cadence. Previews drive their raster externally, avoiding a duplicate raster clock. Animation physics uses elapsed time so higher refresh does not change duration or speed.

Editorial rows cache exact word widths for the current timeline, effective font,
tracking, locale and style recipe. Viewport motion still repacks at its exact
fractional width. First activation waits for actual lyric content rather than
allocating a blank default raster.

Studio previews suspend sampling while paused, locked, or wholly covered by an
opaque Lyric Mode canvas. Source notifications refresh paused seeks and resume
visible previews. Ordinary transparent overlays and previews visible on another
screen remain eligible; OS window occlusion alone is not sufficient evidence.

The Chrome native host bounds Foundation JSON/Data/FileHandle temporaries to one
native-message autorelease pool. Session ordering, commands, publications and
leases remain owned outside that pool and survive until EOF.

Browser playback controls use a bounded FIFO over the host's existing single
command file. One UUID is published at a time; its page acknowledgment or finite
deadline releases the next request. Target changes cancel queued work. Both wall
time and uptime bound waiting requests across sleep, and published commands pin
the host's actual native session. A weak acknowledgment timer exists only while
work is pending. No non-idempotent action is retried with a fresh UUID. Native
Spotify/Music control routing is unchanged. Queued controls do not rebase onto a
different song, even if an earlier Next caused that change.

Classic raster scenes retain their full Retina/oversampled canvas. Their outer
clip bounds are passed to the Metal upload pool; each texture remembers its own
last successful bounds. A new texture is initialized in full, and later uploads
cover the union of its old and new regions, including cleared pixels. Generic
images retain full uploads. Busy textures are skipped without changing their
history, and the actual texture stays alive through completion bookkeeping.

Runtime symbol masks use a bounded canonical source-pixel bucket with at least
the requested density. Known AppKit RGBA16F templates are extracted into compact
alpha masks through Core Graphics; unknown formats retain the original image.
Reference rendering keeps its separate exact-rectangle path. Fractional text
geometry and destination rectangles are unchanged. Geometry updates coalesce
onto an already-running raster clock only after a matching full-size frame
exists; first paint, stopped clocks, external preview drivers and explicit
snapshots remain synchronous.

After a native-style handoff fully retires, unused raster contexts/textures are
released when all GPU readers finish. Ordinary pauses retain the outgoing
pixels until the parent fade completes. This keeps resource ownership aligned
with what is actually visible.

## Foreground player and clock

The controls panel uses the canvas’s level plus one and is ordered after the
canvas, including secure-space reattachment. Lyric Mode’s existing clockBlock
is hosted by a click-through sibling above both the light and lyric/art
container; the same tree is installed in Settings preview. Its original frame,
opacity and finite transition remain owned by the mode view/transition. The
normal macOS lock clock is OS-owned and is not reparented.
