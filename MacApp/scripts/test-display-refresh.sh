#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
refresh_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-display-refresh.XXXXXX")
trap 'rm -rf "$refresh_directory"' EXIT
refresh_output="${1:-build/display-refresh}"
refresh_sources=()
for refresh_source in BeatsDisplayRefresh WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView AmbientLightView; do
 cp "Sources/VerciClone/$refresh_source.swift" "$refresh_directory/$refresh_source.swift"
 refresh_sources+=("$refresh_directory/$refresh_source.swift")
done
cp scripts/test-display-refresh.swift "$refresh_directory/Fixture.swift"
swiftc -swift-version 6 -O "${refresh_sources[@]}" "$refresh_directory/Fixture.swift" -o "$refresh_directory/DisplayRefresh" -framework AppKit -framework MetalKit -framework CoreText -framework QuartzCore -framework ImageIO
mkdir -p "$refresh_directory/home"
CFFIXED_USER_HOME="$refresh_directory/home" "$refresh_directory/DisplayRefresh" "$refresh_output"
python3 - "$refresh_directory" "$refresh_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:]);report=out/'verification.json';data=json.loads(report.read_text())
data['sourceSHA256']={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')}
report.write_text(json.dumps(data,indent=2,sort_keys=True)+'\n')
PYTHON
