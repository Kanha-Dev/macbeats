#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mode_preview_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-mode-preview-tests.XXXXXX")
trap 'rm -rf "$mode_preview_test_directory"' EXIT
mode_preview_sources=(
  WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView AmbientLightView LyricsModels
  AppSettings LyricRomanizer DisplayTopology LyricSourcePolicy ArtworkPalette LumnDashboard LiveLyricsPresentation LockScreenSpace OverlayController ImmersiveSceneLayout
  MacBeatsLockControls MacBeatsLyricModeView LyricSceneWallpaper LockModeTransition MacBeatsAppTheme MacBeatsThemeIllustration MacBeatsWallpaperLibrary MacBeatsAppearanceGalleries MacBeatsSettingsInspector MacBeatsSettingsPreviews MacBeatsWindow MacBeatsWallpaperStudio MacBeatsDisplayLyricModeSettings MacBeatsAppThemeTransition MacBeatsDisplaySettingsSharing MacBeatsModePreview MacBeatsSongProgress
)
for mode_preview_source in "${mode_preview_sources[@]}"; do
  cp "Sources/VerciClone/$mode_preview_source.swift" "$mode_preview_test_directory/$mode_preview_source.swift"
done
for theme_artwork_source in Sources/VerciClone/MacBeatsThemeArtwork*.swift(N); do
  cp "$theme_artwork_source" "$mode_preview_test_directory/${theme_artwork_source:t}"
done
cp scripts/test-mode-preview.swift "$mode_preview_test_directory/test-mode-preview.swift"
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 5 "$mode_preview_test_directory"/*.swift -o "$mode_preview_test_directory/ModePreviewTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
mkdir -p "$mode_preview_test_directory/home"
CFFIXED_USER_HOME="$mode_preview_test_directory/home" "$mode_preview_test_directory/ModePreviewTests"
