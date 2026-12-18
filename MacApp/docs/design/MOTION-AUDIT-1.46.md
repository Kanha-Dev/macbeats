# Per-style motion audit — 1.46

Stages: **1** style handoff, **2** active word change, **3** source-line change.
Each native row below combines the normal and expanded cases by taking the
larger measured value. These are isolated CPU/retained-layer measurements,
rather than presented compositor FPS.

| Native style | Word max CPU ms | Line max CPU ms | Layout snap before → after, pt |
|---|---:|---:|---:|
| Simple | 0.65 | 0.58 | 0.0 → 0.0 |
| Constellation | 2.09 | 0.18 | 0.0 → 0.0 |
| Spotlight | 0.09 | 0.33 | 0.0 → 0.0 |
| Ribbon | 0.27 | 0.07 | 0.0 → 0.0 |
| Divide Ink | 2.29 | 2.18 | 184.2 → 0.0 |
| Sharks | 0.54 | 0.44 | 201.0 → 0.0 |
| Michael Jackson | 0.32 | 0.37 | 184.3 → 0.0 |
| Sunflower | 0.42 | 0.45 | 5.6 → 0.0 |
| Spider-Verse | 0.61 | 0.35 | 256.5 → 0.0 |
| Punk Rocker | 1.02 | 0.84 | 256.8 → 0.0 |
| Haikyuu | 0.30 | 0.24 | 184.2 → 0.0 |
| Blue Lock | 1.43 | 1.21 | 712.2 → 0.0 |
| Naruto | 2.26 | 0.48 | 213.2 → 0.0 |
| Fullmetal Alchemist | 1.07 | 0.56 | 628.8 → 0.0 |

The main later-style defect was a normal AppKit layout pass forcing animations
to their settled endpoints. Incoming/outgoing cue effects also shared global
word progress. The fix preserves retained positions, keeps each cue phase,
starts unpainted glyphs hidden and separates visible ink emphasis from layout.
Punk outgoing local letter jumps fell from 7.76/9.43 pt to numerical zero.
Naruto ink reaches 90% in 100 ms; Divide Ink paint in 92 ms.

CPU cost did not decrease uniformly: analytical context bounds add some work
while hidden whole-word outlines and fill-only path unions remove other work.
All native routine word/line maxima in this matrix remained below 2.294 ms.
Fonts, layout metrics and cache density were retained; 48 Retina comparisons
include pixel-identical Naruto/Punk cases and a tiny antialias change elsewhere.

Stage1 uses a coherent incoming layout beneath the existing outgoing dissolve.
All17 styles are checked in both ordinary and Lyric Mode geometry. The three
classic raster styles are retained as controls. Their real display callbacks
remain heavier; the expanded Fisheye Visual source is deliberately oversampled.
See the separate measured raster results in the validation summary.

Mode-entry validation samples 2,420 states and compares 51 actual Retina native
glyph-mask pairs plus 9 GPU controls. Complete context rows fade before crossing
the moving edge, preserving active lyric position. This includes mixed Japanese
and Latin lyrics and Spotlight captions at the default clock location.

Reproduce from MacApp:

    zsh scripts/test-style-entry.sh
    zsh scripts/test-display-refresh.sh
    zsh scripts/test-native-word-motion.sh
    zsh scripts/test-naruto-line-motion.sh
    zsh scripts/test-raster-motion-audit.sh
    zsh scripts/test-lyric-mode-entry-clipping.sh

The final audit and raw before/after TSV are retained in the dated external
archive. Full Xcode compilation, Intel hardware, a physical second display and
authenticated Lock Screen observation remain separate checks.
