# Mac Beats 1.44 — Naruto performance and Lyric Mode placement

Naruto retains its font, original glyph curves, artwork and Retina resolution.
Word outlines now reuse cached CoreText fill paths instead of performing an
expensive path-normalization operation for every new word. Stable palette and
motif geometry are cached with bounded lifetimes; changing colors still
invalidates the relevant entries.

Lyric Mode now carries the normal lock-screen's vertical lyric focus into its
larger canvas, including a saved custom area. It only moves that focus when
needed to clear the actual clock and player. Entry and return interpolate the
same focus; font size and the ordinary lock-screen layout retain their existing
recipes. App-launched display scenes use the same preference.

In the isolated 2× Retina Naruto comparison, the largest expanded-mode word
update fell from 56.95 ms to 4.10 ms. CPU use in that fixture fell from 15.93% to
10.75% of one core. These are CPU renderer measurements, not a guarantee of
physical compositor frame rate. Twenty multilingual compositions retained
positions and opaque glyph interiors, with small contour-antialiasing changes.

The 1.43 setup/default improvements and Chrome bridge 0.4.4 are retained.
The broad 1.42 timing changes remain rolled back. Saved preferences and media
imports are retained, and no additional permission is required.

See [validation](../VALIDATION.md) for integrated checks and limitations.
