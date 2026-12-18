#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
live_presentation_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-live-presentation-tests.XXXXXX")
trap 'rm -rf "$live_presentation_test_directory"' EXIT
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 \
  Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift Sources/VerciClone/LyricRenderer.swift \
  Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift \
  Sources/VerciClone/AmbientLightView.swift Sources/VerciClone/LyricsModels.swift \
  Sources/VerciClone/LiveLyricsPresentation.swift scripts/test-live-presentation.swift \
  -o "$live_presentation_test_directory/LivePresentationTests" \
  -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
"$live_presentation_test_directory/LivePresentationTests"
