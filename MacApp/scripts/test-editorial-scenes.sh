#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/editorial-scenes
python3 - <<'PY'
from pathlib import Path
source = Path('Sources/VerciClone/ConstellationRenderer.swift').read_text()
needle = '    func render(delta: Double, settled: Bool, time: Double, motion: Double) {\n'
assert source.count(needle) == 1
source = source.replace(needle, needle + '        let perfBegan = ProcessInfo.processInfo.systemUptime\n        defer { EditorialPerfProbe.record(perfBegan) }\n')
Path('build/editorial-scenes/ConstellationRenderer.swift').write_text(source)
PY
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -O -swift-version 6 -parse-as-library Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift Sources/VerciClone/LyricRenderer.swift build/editorial-scenes/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift scripts/test-editorial-scenes.swift -o build/test-editorial-scenes -framework AppKit -framework MetalKit -framework CoreText
build/test-editorial-scenes
