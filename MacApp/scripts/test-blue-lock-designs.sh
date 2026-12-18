#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
blue_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-blue-designs.XXXXXX")
trap 'rm -rf "$blue_directory"' EXIT
blue_output="${1:-build/blue-lock-designs}"
blue_sources=()
for blue_source in BeatsDisplayRefresh WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView; do
 cp "Sources/VerciClone/$blue_source.swift" "$blue_directory/$blue_source.swift"
 blue_sources+=("$blue_directory/$blue_source.swift")
done
cp scripts/test-blue-lock-designs.swift "$blue_directory/Fixture.swift"
swiftc -D MAC_BEATS_RENDER_FIXTURE -swift-version 6 -O "${blue_sources[@]}" "$blue_directory/Fixture.swift" -o "$blue_directory/BlueDesignTests" -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO -framework QuartzCore
mkdir -p "$blue_directory/home" "$blue_output"
CFFIXED_USER_HOME="$blue_directory/home" "$blue_directory/BlueDesignTests" "$blue_output"
python3 - "$blue_directory" "$blue_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:]);p=out/'verification.json';d=json.loads(p.read_text())
d['sourceSHA256']={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in source.glob('*.swift')}
p.write_text(json.dumps(d,indent=2,sort_keys=True)+'\n')
PYTHON
