#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
ui_responsiveness_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-ui-responsiveness.XXXXXX")
trap 'rm -rf "$ui_responsiveness_test_directory"' EXIT
ui_window_source=Sources/VerciClone/MacBeatsWindow.swift
ui_theme_source=Sources/VerciClone/MacBeatsAppTheme.swift
if [[ "${1:-}" == "--baseline" ]]; then
  ui_window_source=build/ui-responsiveness-baseline/MacBeatsWindow.swift
  ui_theme_source=build/ui-responsiveness-baseline/MacBeatsAppTheme.swift
fi
ui_optional_sources=()
for ui_candidate in Sources/VerciClone/DisplayTopology.swift Sources/VerciClone/LyricSourcePolicy.swift; do
  [[ ! -f "$ui_candidate" ]] || ui_optional_sources+=("$ui_candidate")
done
ui_sources=(
  Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift Sources/VerciClone/LyricRenderer.swift Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift
  Sources/VerciClone/AmbientLightView.swift Sources/VerciClone/LyricsModels.swift Sources/VerciClone/AppSettings.swift Sources/VerciClone/LyricRomanizer.swift Sources/VerciClone/ArtworkPalette.swift
  Sources/VerciClone/LumnDashboard.swift Sources/VerciClone/LiveLyricsPresentation.swift Sources/VerciClone/LockScreenSpace.swift Sources/VerciClone/OverlayController.swift Sources/VerciClone/ImmersiveSceneLayout.swift
  Sources/VerciClone/MacBeatsLockControls.swift Sources/VerciClone/MacBeatsLyricModeView.swift Sources/VerciClone/LyricSceneWallpaper.swift Sources/VerciClone/LockModeTransition.swift
  Sources/VerciClone/MacBeatsWallpaperLibrary.swift Sources/VerciClone/MacBeatsAppearanceGalleries.swift Sources/VerciClone/MacBeatsSettingsInspector.swift
  Sources/VerciClone/MacBeatsThemeIllustration.swift Sources/VerciClone/MacBeatsThemeArtwork*.swift(N)
  Sources/VerciClone/MacBeatsDisplaySettingsSharing.swift Sources/VerciClone/MacBeatsAppThemeTransition.swift
  Sources/VerciClone/MacBeatsSettingsPreviews.swift
  Sources/VerciClone/MacBeatsWallpaperStudio.swift "$ui_theme_source" "$ui_window_source" Sources/VerciClone/MacBeatsDisplayLyricModeSettings.swift Sources/VerciClone/MacBeatsModePreview.swift Sources/VerciClone/MacBeatsSongProgress.swift
  "${ui_optional_sources[@]}" scripts/test-ui-responsiveness.swift
)
ui_frozen_sources=()
for ui_source in "${ui_sources[@]}"; do
  cp "$ui_source" "$ui_responsiveness_test_directory/${ui_source:t}"
  ui_frozen_sources+=("$ui_responsiveness_test_directory/${ui_source:t}")
done
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 5 "${ui_frozen_sources[@]}" -o "$ui_responsiveness_test_directory/UIResponsivenessTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
mkdir -p "$ui_responsiveness_test_directory/home"
CFFIXED_USER_HOME="$ui_responsiveness_test_directory/home" "$ui_responsiveness_test_directory/UIResponsivenessTests" "$@"
