# Mac Beats 1.47 — quieter light, clearer cues

This update focuses on Wave Perimeter, Naruto and Blue Lock. Haikyuu and Visual
remain the smoothness references, with their designs unchanged. Existing font
choices, lyric providers, browser bridge and saved appearance preferences are
preserved.

- **Wave Perimeter:** a quieter travelling arc, much less inward spill and a dim
  resting rim. The irregular wave crests remain visible. Existing glow and
  thickness controls keep their values; Perimeter Orbit is unchanged.
- **Naruto:** stable word spacing, one shared phrase-scroll spring and faster
  cue emphasis. A single original vector fill replaces overlapping glyph echoes.
  Tighter, centered layer bounds and simpler decorative stroke composition reduce
  unnecessary drawing work while preserving the font and Naruto artwork.
- **Blue Lock:** the current source word becomes visually dominant on its first
  rendered frame, including after a lyric gap. The previous word retires as a
  faint trace. The lower phrase is brighter and larger, with balanced rows when
  needed instead of squeezing a long phrase into one small line.

Blue Lock now follows the selected cue more directly. The underlying lyric
timestamps still come from the selected source, which can be exact or estimated;
this release does not change catalog matching, source order or provider timing.

Several cache-based Naruto prototypes were evaluated and rejected. The final
version keeps native vector typography and adds no glyph-image cache or extra
renderer source dependency. See the [iteration review](../design/STYLE-POLISH-1.47.md)
for the comparison and its limits.

Validation includes actual Retina glyph pixels, deterministic cue/line movement
and GPU light output. Software snapshot/capture durations are separate from
physical compositor frame rate. The final build and installation evidence is
recorded in [shipping scope](../SHIP-READINESS.md) and [validation](../VALIDATION.md).

Made by  
github:kanha-dev
