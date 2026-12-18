#!/bin/zsh
set -euo pipefail
lyric_art_scripts="${0:A:h}"
cd "${MACBEATS_ART_SOURCE_ROOT:-${lyric_art_scripts:h}}"
lyric_art_tmp=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-final-art.XXXXXX")
trap 'rm -rf "$lyric_art_tmp"' EXIT
lyric_art_sources=(Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricRenderer.swift Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift)
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || lyric_art_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
for lyric_art_source in "${lyric_art_sources[@]}";do cp "$lyric_art_source" "$lyric_art_tmp/${lyric_art_source:t}";done
cp "$lyric_art_scripts/test-lyric-art-variants.swift" "$lyric_art_tmp/Fixture.swift"
lyric_art_out="${1:-build/final-lyric-art}"
python3 -B - "$lyric_art_tmp" "$lyric_art_out" <<'PY2'
import pathlib,hashlib,json,sys
source=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PY2
lyric_art_flags=()
[[ -z "${MACBEATS_ART_BASELINE:-}" ]] || lyric_art_flags+=(-D MACBEATS_ART_BASELINE)
swiftc -O -swift-version 6 -parse-as-library "${lyric_art_flags[@]}" "$lyric_art_tmp"/*.swift -o "$lyric_art_tmp/FinalLyricArtTests" -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
lyric_art_args=("$lyric_art_out")
[[ -z "${2:-}" ]] || lyric_art_args+=("$2")
[[ -z "${3:-}" ]] || lyric_art_args+=("$3")
"$lyric_art_tmp/FinalLyricArtTests" "${lyric_art_args[@]}"
