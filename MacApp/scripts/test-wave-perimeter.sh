#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
wave_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-wave-perimeter.XXXXXX")
trap 'rm -rf "$wave_directory"' EXIT
wave_output="${1:-build/wave-perimeter}"
for wave_source in BeatsDisplayRefresh AmbientLightView; do
    cp "Sources/VerciClone/$wave_source.swift" "$wave_directory/$wave_source.swift"
done
cp scripts/test-wave-perimeter.swift "$wave_directory/Fixture.swift"
swiftc -O -swift-version 6 "$wave_directory"/*.swift -o "$wave_directory/WaveTests" \
    -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
mkdir -p "$wave_directory/home" "$wave_output"
CFFIXED_USER_HOME="$wave_directory/home" "$wave_directory/WaveTests" "$wave_output"
python3 - "$wave_directory" "$wave_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:]); path=out/'verification.json'; report=json.loads(path.read_text())
report['frozenSourceSHA256']={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')}
path.write_text(json.dumps(report,indent=2,sort_keys=True)+'\n')
PYTHON
