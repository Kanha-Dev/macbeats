#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
preview_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-ambient-preview.XXXXXX")
trap 'rm -rf "$preview_directory"' EXIT
preview_output="${1:-build/ambient-preview-canvas}"
for preview_source in BeatsDisplayRefresh AmbientLightView; do
    cp "Sources/VerciClone/$preview_source.swift" "$preview_directory/$preview_source.swift"
done
cp scripts/test-ambient-preview-canvas.swift "$preview_directory/Fixture.swift"
swiftc -O -swift-version 6 "$preview_directory"/*.swift -o "$preview_directory/PreviewTests" \
    -framework AppKit -framework MetalKit -framework ImageIO
mkdir -p "$preview_directory/home" "$preview_output"
CFFIXED_USER_HOME="$preview_directory/home" "$preview_directory/PreviewTests" "$preview_output"
python3 - "$preview_directory" "$preview_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:]); path=out/'verification.json'; report=json.loads(path.read_text())
report['frozenSourceSHA256']={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')}
path.write_text(json.dumps(report,indent=2,sort_keys=True)+'\n')
PYTHON
