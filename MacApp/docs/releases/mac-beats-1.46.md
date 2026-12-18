# Mac Beats 1.46 — lyric motion and Wave light

This update separates style entry, word emphasis and line movement so a slow
visual response is not confused with an expensive drawing frame. Existing
lyric sources, timing selection, Chrome 0.4.4, fonts, wallpaper choices and saved
normal Lock Screen focus are preserved.

## Changes

- One parent display callback samples source time, advances native typography,
  then places the artwork. Embedded native scenes no longer run an independent
  movement clock. Standalone scenes retain their own display clock.
- Style entry uses the existing outgoing dissolve with the new typography
  already arranged in its live pose. New words begin hidden until positioned.
- Each retained word keeps its own effect phase. The next source cue can no
  longer rewind outgoing letter movement, pigment or charge effects.
- Ordinary AppKit layout passes preserve in-flight typography. They no longer
  force later editorial styles to their finished animation state mid-word.
- Visible ink and paint use the existing faster cue envelope. Layout motion
  keeps its separate smooth envelope.
- Divide Ink and Punk Rocker skip whole-word outline construction when their
  visible typography is already composed from individual letters. Fill-only
  scenes retain original CoreText curves; stroked scenes keep normalization.
  Cache density and font metrics are unchanged.
- Context rows fade before their real glyph ink crosses the moving top boundary
  on entering Lyric Mode. Active lyric focus is preserved.
- Wave Perimeter now has a thicker travelling head, unequal tails, irregular
  crests and inward overflow, following the supplied reel's visual direction.
  The original Perimeter Orbit implementation is unchanged.

## Verification scope

The release audit checks style entry, adjacent words and adjacent lines
individually in normal and expanded layouts, with Visual, Constellation and the
classic raster styles retained as controls. Tests include actual Retina glyph
pixels, elapsed-time native integration, real display callbacks, source-packet
clock ownership and renderer retirement. Exact commands and final results are
recorded in the [per-style audit](../design/MOTION-AUDIT-1.46.md), [validation](../VALIDATION.md) and [shipping evidence](../SHIP-READINESS.md).

A requested 120 Hz display link and CPU/GPU execution budgets do not establish
physical compositor frame rate. Intel hardware, a physical second monitor and
a fresh authenticated Lock Screen observation remain separate checks. Local
distribution remains ad hoc signed and not Apple-notarized.

Made by  
github:kanha-dev
