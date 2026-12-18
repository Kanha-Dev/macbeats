#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/constellation-transition
python3 - <<'PY'
from pathlib import Path
source = Path('Sources/VerciClone/ConstellationRenderer.swift').read_text()
needle = '    private func render(delta: Double, settled: Bool, time: Double) {\n'
assert source.count(needle) == 1
source = source.replace(needle, needle + '        let perfBegan = ProcessInfo.processInfo.systemUptime\n        defer { ConstellationPerfProbe.record(perfBegan) }\n')
Path('build/constellation-transition/ConstellationRenderer.swift').write_text(source)
PY
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -O -swift-version 6 -parse-as-library Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift Sources/VerciClone/LyricRenderer.swift build/constellation-transition/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift scripts/test-constellation-transition.swift -o build/test-constellation-transition -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
build/test-constellation-transition
