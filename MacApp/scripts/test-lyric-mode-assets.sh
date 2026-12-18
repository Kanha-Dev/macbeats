#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
asset_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-mode-assets.XXXXXX")
trap 'rm -rf "$asset_test_directory"' EXIT
python3 - "$asset_test_directory" <<'PYCODE'
from pathlib import Path
import sys
out=Path(sys.argv[1]); parts=['import AppKit\n']
for name,declarations in {
 'AppSettings.swift':['enum LyricModeClockStyle:','enum LyricModeWallpaper:'],
 'LyricRenderer.swift':['enum LyricVisualStyle:'],
 'MacBeatsLockControls.swift':['struct LockControlsTheme {','enum LockControlsGeometry {'],
 'LockModeTransition.swift':['enum LockModeTransitionMath {'],
}.items():
 text=Path('Sources/VerciClone',name).read_text()
 for declaration in declarations:
  start=text.index(declaration);end=text.index('{',start)+1;depth=1
  while depth:
   depth+=(text[end]=='{')-(text[end]=='}');end+=1
  parts.append(text[start:end]+'\n')
(out/'ExactModeDeclarations.swift').write_text('\n'.join(parts))
PYCODE
cp Sources/VerciClone/{LyricSceneWallpaper,MacBeatsLyricModeView}.swift "$asset_test_directory/"
cp scripts/test-lyric-mode-assets.swift "$asset_test_directory/"
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -O -swift-version 6 "$asset_test_directory"/*.swift -o "$asset_test_directory/ModeAssetTests" -framework AppKit -framework CoreText -framework ImageIO
"$asset_test_directory/ModeAssetTests" "$asset_test_directory"
