#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
rest_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-lyric-rest.XXXXXX")
trap 'rm -rf "$rest_directory"' EXIT
rest_sources=(Sources/VerciClone/*.swift)
rest_sources=("${(@)rest_sources:#*/main.swift}")
for rest_source in "${rest_sources[@]}"; do
    cp "$rest_source" "$rest_directory/${rest_source:t}"
done
cp scripts/test-lyric-rest.swift "$rest_directory/Fixture.swift"
rest_output="${1:-build/lyric-rest-tests}"
mkdir -p "$rest_output" "$rest_directory/home"
python3 - "$rest_directory" "$rest_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:])
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
swiftc -swift-version 5 "$rest_directory"/*.swift -o "$rest_directory/LyricRestTests" \
    -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO -framework CoreAudio -framework IOKit
CFFIXED_USER_HOME="$rest_directory/home" MAC_BEATS_FIXTURE_HOME="$rest_directory/home" "$rest_directory/LyricRestTests" "$rest_output"
