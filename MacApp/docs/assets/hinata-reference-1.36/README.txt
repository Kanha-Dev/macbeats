Hinata vector pose source — Mac Beats1.36

Runtime asset: Resources/ThemeMotion/HinataSpikeVector-v1.pdf.
Eight vector-only pages, traced offline from the accepted rear-facing pose atlas.
The source PNG is preserved at docs/assets/hinata-reference-1.35/HinataSpikeAtlas-v2.png
(SHA c4fd568171a3e18cf9ca5b4621414be5c61a1cc3ecee4c0b5180267aa0fb53b5).
The PNG is not a runtime resource/fallback.

Reproduction (external virtualenv only):
  uv venv /path/to/external/tools
  uv pip install --python /path/to/external/tools/bin/python vtracer==0.6.12 pillow==12.0.0
  /path/to/external/tools/bin/python scripts/vectorize-hinata.py docs/assets/hinata-reference-1.35/HinataSpikeAtlas-v2.png Resources/ThemeMotion/HinataSpikeVector-v1.pdf --quality 5 --work /path/to/external/trace

The generated figure is reference-led artwork, not a literal pixel copy.
Offline tracing preserves the existing eight poses, silhouette and shading;
it does not invent missing source detail. The sole Whip spike timeline uses this vector source with a native blue/yellow
volleyball, spin, trails and impact. Retired timing profiles are archived. Native crossfades remain
brief aligned source-pose dissolves rather than60individuallyredrawnposes.

VTracer0.6.12 and Pillow12.0.0 are developer-only conversion tools. They are not
app dependencies and are never invoked at runtime. PDF rendering uses
CoreGraphics, with one cached document/pages and the existing finite clock.
