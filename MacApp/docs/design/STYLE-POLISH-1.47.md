# Wave, Naruto and Blue Lock — 1.47 iteration review

The review separates three questions: how a style enters, how a new word becomes
visible and how the next phrase moves into place. Haikyuu and Visual supply the
existing smoothness references. Their designs and all original font choices
remain unchanged. Browser integration, lyric lookup and provider ordering are
outside this change.

The dated external evidence is retained under
`Mac Beats Archives/2026-11-09-naruto-blue-wave-1.47/validation/`. Experimental
alternatives stay there; they are not additional choices or caches in the app.

## Wave Perimeter

The 1.46 wave had substantially more total light and spill than Orbit at the
same settings. Reducing exposure alone left a wide haze, so the subsequent
revisions also narrowed the luminous body, shortened the bright trail and
reduced the resting rim and halo.

| Revision | Sampled integrated alpha relative to Orbit | Assessment |
|---|---:|---|
| 1.46 control | 6.10× | Too much light for the requested subtle look. |
| Lower exposure | 3.29× | Quieter, but still a broad illuminated band. |
| Tailored band and spill | 1.34× | Clear crests with much less haze; the head remained strong. |
| Subtle travelling arc — selected | 0.78× | Closest to Orbit's restrained amount of light while retaining a wave profile. |

These measurements average five sampled phases at identical geometry, colors,
thickness and glow. The selected revision has about 87% less integrated alpha
and 92% less alpha beyond the first 20 pixels than the 1.46 control. These are
rendered-pixel measurements under those settings, rather than a universal
perceived-brightness percentage.

Actual GPU output retains an irregular crest, a distinguishable travelling head
and a transparent center. Blue, amber and white checks supplement the original
purple comparison. Retina geometry, phase wrapping, pause/resume and the existing
display-clock policy are covered. The non-Wave source and Orbit comparison pixels
are unchanged; user glow/thickness preferences are not rewritten.

## Naruto

The remaining roughness had several components. Word emphasis changed measured
neighbour spacing; independent word movement and decorative drift added motion
to a moving phrase. Each complex Chalkduster word also had overlapping vector
copies. Finally, translucent layer composition made software captures expensive
even when the frame-update callback itself was cheap.

| Step | What was tested | Result |
|---|---|---|
| Single vector fill | Hide the offset echo/glow copies of the same glyph path. | Retained the original typeface while reducing duplicate contour drawing. |
| Stable word advances | Reserve consistent measured word widths; use a smaller cue punch without repacking neighbours. | Cue emphasis no longer repacks the measured word advances. |
| Shared phrase scroll | Move the phrase through one critically damped row state and remove per-word decorative drift. | Made line motion easier to follow and reduced the tested 95% settling time from about 267 ms to 183 ms. |
| Cached alpha image | Rasterize original curves once, then tint retained masks. | Rejected: cold mask construction introduced hitches and additional cache ownership. |
| Retained text mask | Let a text layer provide the mask. | Rejected: cheap setup did not improve the measured warm software draw enough over the vector approach. |
| Tight bounds and stroke composition — selected | Keep the stable vector design; give word parents centered bounds and bake each isolated ornament stroke's opacity into its stroke color. | Reduced unnecessary composition work without adding a bitmap cache. |

The selected bounds remain symmetric around local coordinate zero, preserving
each word's position and rotation pivot. The ornament change applies to isolated
stroke-only shape layers, not to an arbitrary group of overlapping child layers.

Independent decoded Retina comparisons of the stable-vector and final versions
show byte-identical glyph-only captures in normal and expanded layouts. Full
scene captures differ only by small RGB rounding, with a maximum channel
difference of 2/255 in the compared frames. No material overlap brightening or
coordinate shift was found there.

In one controlled comparison, the warm full-scene software capture decreased
from about 264/237 ms to 109/104 ms for normal/expanded scenes. This measures
native layer capture into an image, **not** the app's displayed frame interval or
physical FPS. The result supports the composition change; it does not establish
a 120 FPS claim. The app retains native vector glyphs and its existing Retina
density rather than shipping the rejected image-mask helper.

## Blue Lock

The selected source cue and the visible hero word were not playing equivalent
roles during the old transition: the incoming word began near zero opacity while
the previous word remained prominent. The lower phrase also waited before
fading in and was small and dim. Short cues could spend a large part of their
duration in that transition.

| Revision | What changed | Assessment |
|---|---|---|
| Shorter fade | Shorten the hero transition and remove the lower phrase's explicit wait. | Insufficient by itself; the old hero still dominated the first rendered sample. |
| Immediate cue dominance | Start the current hero strongly and retire the old word as a faint trace. | The sampled new-word share rose from about 4% to 91% at the first 120 Hz integration sample. |
| Brighter single-ink phrase | Increase phrase scale and opacity and remove offset color echoes from the lower text. | Improved actual glyph visibility without changing the font. |
| Balanced phrase rows — selected | Fit longer phrases in balanced rows, retain the brighter cue treatment and handle lyric-gap resumption directly. | Uses the available area for readable context instead of an increasingly small single line. |

The first-sample percentage is the incoming hero's share of the retained hero
opacity at that synthetic cue boundary. It measures presentation dominance,
not the accuracy of a provider's timestamps. Mixed Japanese/Latin and several
viewport sizes are included in the focused evidence.

The football, kicking foot, trajectory and shadow use a separate height-aware
bottom lane, clear of both footer rows even in shallow 300-point areas.

The new-word treatment also avoids carrying the previous sentence's rest fade
into the first active cue after a gap. The football/artwork keeps its own
continuous motion rather than restarting the song clock.

## Validation boundaries and reproduction

All measurements above use actual production-style geometry or captured pixels,
with separate source/cue, configuration and rendering checks. Native frame-update
cost, software snapshot cost, GPU command duration and physical presentation FPS
are different measurements. Their values should not be substituted for each
other.

The maintained focused checks include:

```sh
zsh scripts/test-wave-perimeter.sh
zsh scripts/test-naruto-rendering.sh
zsh scripts/test-naruto-optimized-motion.sh
zsh scripts/test-naruto-line-motion.sh
zsh scripts/test-blue-cue-legibility.sh
zsh scripts/test-style-entry.sh
zsh scripts/test-lyric-mode-entry-clipping.sh
```

The typography changes are in
[`ConstellationRenderer.swift`](../../Sources/VerciClone/ConstellationRenderer.swift):
the Naruto row state and `rowTargets`, centered word bounds, isolated
`LyricEncoreScene` strokes, `renderBlueHero` and `blueFooterLayout`. The Wave
shader is in [`AmbientLightView.swift`](../../Sources/VerciClone/AmbientLightView.swift).

See [shipping scope](../SHIP-READINESS.md) and [validation](../VALIDATION.md) for
the final integrated regression, architecture-build and installer results.
The final full-parent comparison includes the outer Chakra and motif banks:
Naruto warm software composition measured 469/457 ms in 1.46 and 294/292 ms in
the selected version (normal/Lyric Mode). Haikyuu stayed near 267–274 ms. This is
about 36–37% less full-parent software-capture work, separate from the larger
native Encore improvement. It is not displayed FPS.

Physical authenticated Lock Screen observation and compositor frame rate remain
separate checks. This change adds no browser or provider behavior and makes no
new claim of catalog-wide exact lyric timing.
