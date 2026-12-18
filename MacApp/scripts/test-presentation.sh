#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift Sources/VerciClone/LyricRenderer.swift Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift Sources/VerciClone/AmbientLightView.swift Sources/VerciClone/LyricsModels.swift Sources/VerciClone/AppSettings.swift Sources/VerciClone/DisplayTopology.swift Sources/VerciClone/LyricRomanizer.swift Sources/VerciClone/LyricSourcePolicy.swift scripts/test-presentation.swift -o build/test-presentation -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
build/test-presentation
