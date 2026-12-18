#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
lyric_art_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-lyric-art.XXXXXX")
trap 'rm -rf "$lyric_art_directory"' EXIT
lyric_art_sources=(Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricRenderer.swift
  Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift
  Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift
  scripts/test-lyric-backdrops.swift)
for lyric_art_source in "${lyric_art_sources[@]}"; do cp "$lyric_art_source" "$lyric_art_directory/${lyric_art_source:t}"; done
lyric_art_output="${1:-build/lyric-backdrop-tests}"
python3 - "$lyric_art_directory" "$lyric_art_output" <<'PY'
import hashlib,json,pathlib,sys
source=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PY
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 -parse-as-library "$lyric_art_directory"/*.swift \
  -o "$lyric_art_directory/LyricBackdropTests" -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
"$lyric_art_directory/LyricBackdropTests" "$lyric_art_output" "${@:2}"
