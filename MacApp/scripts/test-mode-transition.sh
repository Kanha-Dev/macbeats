#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
transition_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-mode-transition.XXXXXX")
trap 'rm -rf "$transition_test_directory"' EXIT
transition_sources=(WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView AmbientLightView LyricsModels AppSettings LyricRomanizer DisplayTopology LyricSourcePolicy ArtworkPalette LumnDashboard LiveLyricsPresentation LockScreenSpace OverlayController MacBeatsLockControls MacBeatsLyricModeView LyricSceneWallpaper LockModeTransition ImmersiveSceneLayout)
for transition_source in "${transition_sources[@]}"; do
  cp "Sources/VerciClone/$transition_source.swift" "$transition_test_directory/$transition_source.swift"
done
cp scripts/test-mode-transition.swift "$transition_test_directory/test-mode-transition.swift"
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 5 "$transition_test_directory"/*.swift -o "$transition_test_directory/ModeTransitionTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
mkdir -p "$transition_test_directory/home"
CFFIXED_USER_HOME="$transition_test_directory/home" "$transition_test_directory/ModeTransitionTests"
