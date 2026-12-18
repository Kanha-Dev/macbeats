#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
metric_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-row-metrics.XXXXXX")
trap 'rm -rf "$metric_directory"' EXIT
metric_sources=()
for metric_source in BeatsDisplayRefresh WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView; do
    cp "Sources/VerciClone/$metric_source.swift" "$metric_directory/$metric_source.swift"
    metric_sources+=("$metric_directory/$metric_source.swift")
done
cp scripts/test-row-metric-cache.swift "$metric_directory/Fixture.swift"
metric_output="${1:-build/row-metric-cache}"
mkdir -p "$metric_output" "$metric_directory/home"
python3 - "$metric_directory" "$metric_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:])
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
swiftc -swift-version 6 -O "${metric_sources[@]}" "$metric_directory/Fixture.swift" -o "$metric_directory/RowMetricTests" \
    -framework AppKit -framework MetalKit -framework CoreText -framework QuartzCore
CFFIXED_USER_HOME="$metric_directory/home" "$metric_directory/RowMetricTests" "$metric_output"
