#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
ui_preview_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-app-theme-tests.XXXXXX")
trap 'rm -rf "$ui_preview_test_directory"' EXIT
theme_test_sources=(
  Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricRenderer.swift \
  Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift \
  Sources/VerciClone/AmbientLightView.swift Sources/VerciClone/LyricsModels.swift \
  Sources/VerciClone/AppSettings.swift Sources/VerciClone/LyricRomanizer.swift Sources/VerciClone/ArtworkPalette.swift Sources/VerciClone/DisplayTopology.swift Sources/VerciClone/LyricSourcePolicy.swift \
  Sources/VerciClone/LumnDashboard.swift Sources/VerciClone/LiveLyricsPresentation.swift \
  Sources/VerciClone/LockScreenSpace.swift Sources/VerciClone/OverlayController.swift Sources/VerciClone/ImmersiveSceneLayout.swift \
  Sources/VerciClone/MacBeatsLockControls.swift Sources/VerciClone/MacBeatsLyricModeView.swift Sources/VerciClone/LockModeTransition.swift \
  Sources/VerciClone/MacBeatsAppTheme.swift Sources/VerciClone/MacBeatsAppThemeTransition.swift Sources/VerciClone/LyricBackdrop*.swift(N) Sources/VerciClone/LyricSceneWallpaper.swift Sources/VerciClone/MacBeatsThemeIllustration.swift Sources/VerciClone/MacBeatsThemeArtwork*.swift(N) Sources/VerciClone/MacBeatsWallpaperLibrary.swift Sources/VerciClone/MacBeatsAppearanceGalleries.swift Sources/VerciClone/MacBeatsSettingsInspector.swift Sources/VerciClone/MacBeatsSettingsPreviews.swift Sources/VerciClone/MacBeatsWindow.swift Sources/VerciClone/MacBeatsWallpaperStudio.swift Sources/VerciClone/MacBeatsDisplaySettingsSharing.swift Sources/VerciClone/MacBeatsDisplayLyricModeSettings.swift Sources/VerciClone/MacBeatsModePreview.swift Sources/VerciClone/MacBeatsSongProgress.swift \
  scripts/test-app-themes.swift
)
theme_frozen_sources=()
for theme_source in "${theme_test_sources[@]}"; do
  cp "$theme_source" "$ui_preview_test_directory/${theme_source:t}"
  theme_frozen_sources+=("$ui_preview_test_directory/${theme_source:t}")
done
cp scripts/test-theme-ocr.swift "$ui_preview_test_directory/test-theme-ocr.swift"
theme_test_output="${1:-build/app-theme-tests}"
python3 - "$ui_preview_test_directory" "$theme_test_output" <<'PY'
import hashlib,json,pathlib,sys
source=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
data={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')}
(out/'frozen-inputs.json').write_text(json.dumps(data,indent=2,sort_keys=True)+'\n')
PY
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 5 "${theme_frozen_sources[@]}" -o "$ui_preview_test_directory/AppThemeTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
swiftc -swift-version 6 -parse-as-library "$ui_preview_test_directory/test-theme-ocr.swift" -o "$ui_preview_test_directory/ThemeOCR" \
  -framework Foundation -framework CoreGraphics -framework ImageIO -framework Vision
mkdir -p "$ui_preview_test_directory/home"
MAC_BEATS_THEME_OCR_HELPER="$ui_preview_test_directory/ThemeOCR" CFFIXED_USER_HOME="$ui_preview_test_directory/home" "$ui_preview_test_directory/AppThemeTests" "$theme_test_output"
