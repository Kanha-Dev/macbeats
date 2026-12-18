#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
transition_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-rest-transition.XXXXXX")
trap 'rm -rf "$transition_directory"' EXIT
transition_sources=()
for transition_source in BeatsDisplayRefresh WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView; do
    cp "Sources/VerciClone/$transition_source.swift" "$transition_directory/$transition_source.swift"
    transition_sources+=("$transition_directory/$transition_source.swift")
done
cp scripts/test-lyric-rest-transition.swift "$transition_directory/Fixture.swift"
transition_output="${1:?Provide an explicit output directory}"
mkdir -p "$transition_output" "$transition_directory/home"
python3 - "$transition_directory" "$transition_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,output=map(pathlib.Path,sys.argv[1:])
(output/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
swiftc -D MAC_BEATS_RENDER_FIXTURE -swift-version 6 -O "${transition_sources[@]}" "$transition_directory/Fixture.swift" -o "$transition_directory/RestTransitionTests" \
    -framework AppKit -framework MetalKit -framework CoreText -framework QuartzCore -framework ImageIO
CFFIXED_USER_HOME="$transition_directory/home" "$transition_directory/RestTransitionTests" "$transition_output"
