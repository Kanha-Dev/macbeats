#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
naruto_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-naruto-optimized.XXXXXX")
trap 'rm -rf "$naruto_directory"' EXIT
naruto_sources=()
for naruto_source in BeatsDisplayRefresh WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView; do
 cp "Sources/VerciClone/$naruto_source.swift" "$naruto_directory/$naruto_source.swift"
 naruto_sources+=("$naruto_directory/$naruto_source.swift")
done
cp scripts/test-naruto-optimized-motion.swift "$naruto_directory/Fixture.swift"
naruto_output="${1:-build/naruto-optimized-motion}"
mkdir -p "$naruto_output" "$naruto_directory/home"
python3 - "$naruto_directory" "$naruto_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:])
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
swiftc -D MAC_BEATS_RENDER_FIXTURE -swift-version 6 -O "${naruto_sources[@]}" "$naruto_directory/Fixture.swift" -o "$naruto_directory/NarutoOptimized" -framework AppKit -framework MetalKit -framework CoreText -framework QuartzCore
CFFIXED_USER_HOME="$naruto_directory/home" "$naruto_directory/NarutoOptimized" "$naruto_output"
