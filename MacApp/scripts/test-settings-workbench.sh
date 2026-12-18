#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
ui_preview_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-settings-workbench.XXXXXX")
trap 'rm -rf "$ui_preview_test_directory"' EXIT
theme_test_sources=(
  Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift Sources/VerciClone/LyricRenderer.swift \
  Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift \
  Sources/VerciClone/AmbientLightView.swift Sources/VerciClone/LyricsModels.swift \
  Sources/VerciClone/AppSettings.swift Sources/VerciClone/LyricRomanizer.swift Sources/VerciClone/ArtworkPalette.swift Sources/VerciClone/DisplayTopology.swift Sources/VerciClone/LyricSourcePolicy.swift \
  Sources/VerciClone/LumnDashboard.swift Sources/VerciClone/LiveLyricsPresentation.swift \
  Sources/VerciClone/LockScreenSpace.swift Sources/VerciClone/OverlayController.swift Sources/VerciClone/ImmersiveSceneLayout.swift \
  Sources/VerciClone/MacBeatsLockControls.swift Sources/VerciClone/MacBeatsLyricModeView.swift Sources/VerciClone/LyricSceneWallpaper.swift Sources/VerciClone/LockModeTransition.swift \
  Sources/VerciClone/MacBeatsAppTheme.swift Sources/VerciClone/MacBeatsThemeIllustration.swift Sources/VerciClone/MacBeatsThemeArtwork*.swift(N) Sources/VerciClone/MacBeatsWallpaperLibrary.swift Sources/VerciClone/MacBeatsAppearanceGalleries.swift Sources/VerciClone/MacBeatsSettingsInspector.swift Sources/VerciClone/MacBeatsSettingsPreviews.swift Sources/VerciClone/MacBeatsWindow.swift Sources/VerciClone/MacBeatsWallpaperStudio.swift Sources/VerciClone/MacBeatsDisplaySettingsSharing.swift Sources/VerciClone/MacBeatsAppThemeTransition.swift Sources/VerciClone/MacBeatsDisplayLyricModeSettings.swift Sources/VerciClone/MacBeatsModePreview.swift Sources/VerciClone/MacBeatsSongProgress.swift \
  scripts/test-settings-workbench.swift
)
theme_frozen_sources=()
for theme_source in "${theme_test_sources[@]}"; do
  cp "$theme_source" "$ui_preview_test_directory/${theme_source:t}"
  theme_frozen_sources+=("$ui_preview_test_directory/${theme_source:t}")
done
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 5 "${theme_frozen_sources[@]}" -o "$ui_preview_test_directory/WorkbenchTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
cp Resources/*Paint.png "$ui_preview_test_directory/"
mkdir -p "$ui_preview_test_directory/home"
CFFIXED_USER_HOME="$ui_preview_test_directory/home" "$ui_preview_test_directory/WorkbenchTests" "${1:-build/settings-workbench-1.12}"
