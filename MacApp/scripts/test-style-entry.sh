#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
entry_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-style-entry.XXXXXX")
trap 'rm -rf "$entry_directory"' EXIT
entry_output="${1:-build/style-entry}"
entry_sources=()
for entry_source in BeatsDisplayRefresh WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView AmbientLightView; do
 cp "Sources/VerciClone/$entry_source.swift" "$entry_directory/$entry_source.swift"
 entry_sources+=("$entry_directory/$entry_source.swift")
done
cp scripts/test-style-entry.swift "$entry_directory/Fixture.swift"
swiftc -swift-version 6 -O -D MAC_BEATS_RENDER_FIXTURE "${entry_sources[@]}" "$entry_directory/Fixture.swift" -o "$entry_directory/StyleEntry" -framework AppKit -framework MetalKit -framework CoreText -framework QuartzCore -framework ImageIO
mkdir -p "$entry_directory/home"
CFFIXED_USER_HOME="$entry_directory/home" "$entry_directory/StyleEntry" "$entry_output"
python3 - "$entry_directory" "$entry_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:]);report=out/'verification.json';data=json.loads(report.read_text())
data['sourceSHA256']={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')}
report.write_text(json.dumps(data,indent=2,sort_keys=True)+'\n')
PYTHON
