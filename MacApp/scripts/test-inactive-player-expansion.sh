#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
display_mode_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-display-mode.XXXXXX")
trap 'rm -rf "$display_mode_directory"' EXIT
display_mode_sources=(Sources/VerciClone/*.swift)
display_mode_sources=("${(@)display_mode_sources:#*/main.swift}")
for display_mode_source in "${display_mode_sources[@]}"; do
  cp "$display_mode_source" "$display_mode_directory/${display_mode_source:t}"
done
cp scripts/test-inactive-player-expansion.swift "$display_mode_directory/Fixture.swift"
display_mode_output="${1:-build/inactive-player-expansion-tests}"
python3 - "$display_mode_directory" "$display_mode_output" <<'PY'
import hashlib,json,pathlib,sys
source=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
data={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')}
(out/'frozen-inputs.json').write_text(json.dumps(data,indent=2,sort_keys=True)+'\n')
PY
swiftc -swift-version 5 "$display_mode_directory"/*.swift -o "$display_mode_directory/InactivePlayerExpansionTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO -framework CoreAudio -framework IOKit
mkdir -p "$display_mode_directory/home"
CFFIXED_USER_HOME="$display_mode_directory/home" MAC_BEATS_FIXTURE_HOME="$display_mode_directory/home" "$display_mode_directory/InactivePlayerExpansionTests" "$display_mode_output"
