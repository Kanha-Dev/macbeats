#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
focus_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-lyric-focus.XXXXXX")
trap 'rm -rf "$focus_directory"' EXIT
focus_sources=(Sources/VerciClone/*.swift)
focus_sources=("${(@)focus_sources:#*/main.swift}")
for focus_source in "${focus_sources[@]}"; do
    cp "$focus_source" "$focus_directory/${focus_source:t}"
done
cp scripts/test-lyric-mode-focus.swift "$focus_directory/Fixture.swift"
focus_output="${1:-build/lyric-mode-focus-tests}"
mkdir -p "$focus_output" "$focus_directory/home"
python3 - "$focus_directory" "$focus_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:])
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
swiftc -swift-version 5 "$focus_directory"/*.swift -o "$focus_directory/LyricFocusTests" \
    -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO -framework CoreAudio -framework IOKit
CFFIXED_USER_HOME="$focus_directory/home" MAC_BEATS_FIXTURE_HOME="$focus_directory/home" "$focus_directory/LyricFocusTests" "$focus_output"
