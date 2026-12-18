# Exact-photo Isagi vector provenance

This offline recipe generates the five cached path sets in
`MacBeatsThemeArtworkBlueLockSketch.swift`. It uses the exact supplied 596×335
photo, native Vision contours and conservative polygon simplification. It does
not invent a different portrait. The photo and Vision are never used at runtime.

Run on macOS with Apple Command Line Tools/Swift SDK:

```sh
python3 regenerate-vectors.py --output /tmp/macbeats-isagi-vectors
```

The Swift extractor also accepts input PNG, output directory and mode
(`coarse`, `fine`, `dark`, `middle` or `skin`) as positional arguments.

The script checks the reference SHA256 and reproduces the committed path data.
Its output is a reviewable Swift constants fragment, SVG/PNG contour previews,
raw contour data and a regeneration report. Copy the fragment into the renderer
only after a native comparison; SDK updates can change Vision contour ordering.

The renderer adds themed line hierarchy, source-mask underpainting, clipped
hatching and edge feathering. These styling choices do not alter facial anatomy.
From Mac Beats 1.33, this portrait is the single Blue Lock presentation, with
the accepted field/equipment/puzzle composition behind it. Runtime requires no
additional package or image.

Source SHA256: `2f29ea76520663b397282328ba4dd2fb545b95a476150f4114b7341324f3fcb4`.
