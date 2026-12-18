#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -O -swift-version 6 -parse-as-library Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift Sources/VerciClone/LyricRenderer.swift Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift scripts/test-word-art-handoff-1.13.swift -o build/test-word-art-handoff-1.13 -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
build/test-word-art-handoff-1.13
