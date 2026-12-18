#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
desktop_layout_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-desktop-layout.XXXXXX")
trap 'rm -rf "$desktop_layout_directory"' EXIT
# Compile the actual clock view and exact small shared declarations. This keeps
# geometry/Retina tests independent of other renderer and app-shell work.
python3 - "$desktop_layout_directory" <<'PY'
from pathlib import Path
import sys
out=Path(sys.argv[1]); parts=['import AppKit\n']
for name, declarations in {
    'AppSettings.swift':['enum LyricModeClockStyle:', 'enum LyricModeWallpaper:'],
    'LyricRenderer.swift':['enum LyricVisualStyle:'],
    'MacBeatsLockControls.swift':['struct LockControlsTheme {', 'enum LockControlsGeometry {'],
    'LockModeTransition.swift':['enum LockModeTransitionMath {'],
}.items():
    text=Path('Sources/VerciClone',name).read_text()
    for declaration in declarations:
        start=text.index(declaration); opening=text.index('{',start); end=opening+1; depth=1
        while depth:
            depth+=(text[end]=='{')-(text[end]=='}'); end+=1
        parts.append(text[start:end]+'\n')
(out/'ExactDesktopDeclarations.swift').write_text('\n'.join(parts))
PY
cp Sources/VerciClone/LyricSceneWallpaper.swift "$desktop_layout_directory/LyricSceneWallpaper.swift"
cp Sources/VerciClone/MacBeatsLyricModeView.swift "$desktop_layout_directory/MacBeatsLyricModeView.swift"
cp scripts/test-desktop-layout.swift "$desktop_layout_directory/test-desktop-layout.swift"
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 "$desktop_layout_directory"/*.swift -o "$desktop_layout_directory/DesktopLayoutTests" \
  -framework AppKit -framework CoreText -framework ImageIO
"$desktop_layout_directory/DesktopLayoutTests" "${1:-build/desktop-layout}"
