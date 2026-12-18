#!/bin/zsh
set -euo pipefail
theme_workbench_scripts="${0:A:h}"
cd "${theme_workbench_scripts:h}"
if [[ -n "${MACBEATS_THEME_SOURCE_ROOT:-}" ]]; then
  cd "$MACBEATS_THEME_SOURCE_ROOT"
fi
ui_preview_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-app-theme-tests.XXXXXX")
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
  ${theme_workbench_scripts}/test-theme-workbench.swift
)
theme_frozen_sources=()
for theme_source in "${theme_test_sources[@]}"; do
  cp "$theme_source" "$ui_preview_test_directory/${theme_source:t}"
  theme_frozen_sources+=("$ui_preview_test_directory/${theme_source:t}")
done
theme_test_output="${1:-build/theme-workbench-1.23}"
python3 - "$ui_preview_test_directory" "$theme_test_output" <<'PY'
import hashlib,json,pathlib,sys
source=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
data={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')}
(out/'frozen-inputs.json').write_text(json.dumps(data,indent=2,sort_keys=True)+'\n')
PY
theme_workbench_flags=()
[[ ! -f "$ui_preview_test_directory/MacBeatsThemeArtwork.swift" ]] || theme_workbench_flags+=(-D MACBEATS_ART_DIRECTION_122)
if python3 -c 'import pathlib,sys; sys.exit("enum BeatsThemeSurfaceAssets" not in pathlib.Path(sys.argv[1]).read_text())' "$ui_preview_test_directory/MacBeatsAppTheme.swift"; then
  theme_workbench_flags+=(-D MACBEATS_CHARCOAL_THEME_122)
fi
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 5 "${theme_workbench_flags[@]}" "${theme_frozen_sources[@]}" -o "$ui_preview_test_directory/ThemeWorkbenchTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
python3 - "$ui_preview_test_directory" <<'PY'
import hashlib,pathlib,sys
frozen=pathlib.Path(sys.argv[1]);root=pathlib.Path('Sources/VerciClone')
changed=[p.name for p in frozen.glob('*.swift') if (root/p.name).is_file() and hashlib.sha256(p.read_bytes()).digest()!=hashlib.sha256((root/p.name).read_bytes()).digest()]
if changed: raise SystemExit('Workbench sources changed during fixture compilation; freeze and rerun: '+', '.join(changed))
PY
if [[ -n "${MACBEATS_THEME_BINARY_OUT:-}" ]]; then
  mkdir -p "${MACBEATS_THEME_BINARY_OUT:h}"
  cp "$ui_preview_test_directory/ThemeWorkbenchTests" "$MACBEATS_THEME_BINARY_OUT"
fi
if [[ "${MACBEATS_THEME_BUILD_ONLY:-0}" == "1" ]]; then
  print "Compiled native workbench fixture; no UI execution"
  exit 0
fi
mkdir -p "$ui_preview_test_directory/home"
CFFIXED_USER_HOME="$ui_preview_test_directory/home" "$ui_preview_test_directory/ThemeWorkbenchTests" "$theme_test_output"
