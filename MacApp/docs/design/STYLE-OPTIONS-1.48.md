# Selectable light and Blue Lock designs — 1.48

The complete 1.47 source, selected installer, installed application and private
settings export were backed up before editing. Evidence and generated captures
stay outside the transferable project in
`Mac Beats Archives/2026-11-09-wave-blue-1.48/validation/`.

## Five Wave versions

`WavePerimeterDesign` is a public, persistent choice, separate from the main
lighting mode. Its value travels through `AppSettings`, `PlaybackCoordinator`,
`AmbientRenderState` and the existing Metal uniform buffer. Preview and runtime
use the same shader. Desktop, Lock Screen and independent display scenes inherit
the selected light version.

| Version | Added character |
|---|---|
| Ripple | Close, crisp waves and a short wake |
| Surge | Fuller double crests and a brighter ribbon |
| Crest | Layered peaks and an inner filament |
| Undertow | Counter-flowing strands |
| Overflow | The fullest body, crests, wisps and wake |

The [reference reel](https://www.instagram.com/reel/Dfd_V9_gh33/) was replayed directly. Its bright travelling head, upper
notch/edge emphasis and dim opposite edges guide the designs. A phone recording
of a screen does not establish pixel-identical luminance or shape. Orbit's
original branch remains independently comparable. The three additional modes
use the same rounded/notched edge path and timing infrastructure.

## Blue Lock renderer

`BlueLockDesign` is independent of historical internal refinement stages. It
travels in `LyricRenderState`, with an optional per-display override. Older
profiles lacking the field still decode; an unknown future design string falls
back without discarding the other profile settings.

The dedicated Blue renderer uses tight native vector glyphs, one visible fill,
measured footer rows and retained accent geometry. A stable conservative text
cover prevents moving words from invalidating the artwork mask every frame.
Design-only changes use the existing finite style dissolve; inactive styles do
not dissolve when a Blue preference changes. Provider cue timestamps remain
unchanged.

## Preview and validation boundaries

Explicit Demo supplies only local preview energy. Live mode still hides lights
when playback stops or no ambient sample exists. Hidden/covered previews suspend
their clocks. Same-selection gallery presses remain no-ops.

Installed inspection caught an oversized-wave preview and a misleading paused
label while Demo was running. The preview now uses a 1600-point virtual scene
at its own aspect ratio, with only the small view's actual Retina backing
pixels. This keeps wave thickness and rounded corners in proportion without a
full-screen texture. Nil logical-size overrides preserve normal runtime
geometry and existing shader recipes. Inspector facts distinguish Demo and
identify the selected Wave/Blue Lock version.

Dedicated fixtures exercise actual pixels, word/line timing, persistence,
independent/shared display configuration and preview handoffs. Final results
belong in [validation](../VALIDATION.md) and [shipping evidence](../SHIP-READINESS.md).
GPU command costs and software capture durations are not physical compositor
frame-rate measurements.
