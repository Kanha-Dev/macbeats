#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
preview_clock_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-preview-clock.XXXXXX")
trap 'rm -rf "$preview_clock_directory"' EXIT
cp Sources/VerciClone/MacBeatsSettingsPreviews.swift "$preview_clock_directory/MacBeatsSettingsPreviews.swift"
python3 - "$preview_clock_directory" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1]);source=(root/'MacBeatsSettingsPreviews.swift').read_text()
start=source.index('@MainActor class BeatsVisiblePreview:');opening=source.index('{',start);depth=1;end=opening+1
while depth:
    depth += (source[end]=='{')-(source[end]=='}');end += 1
(root/'PreviewClock.swift').write_text('import AppKit\n'+source[start:end]+'\n')
PY
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 \
  Sources/VerciClone/WordVisualMap.swift Sources/VerciClone/LyricBackdropArtwork.swift Sources/VerciClone/LyricBackdropScene.swift \
  Sources/VerciClone/LyricRenderer.swift Sources/VerciClone/ConstellationRenderer.swift Sources/VerciClone/RuntimeMetalView.swift \
  Sources/VerciClone/AmbientLightView.swift Sources/VerciClone/LyricsModels.swift Sources/VerciClone/LiveLyricsPresentation.swift \
  "$preview_clock_directory/PreviewClock.swift" scripts/test-preview-clock-lifecycle.swift \
  -o "$preview_clock_directory/PreviewClockTests" -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
"$preview_clock_directory/PreviewClockTests" "$@"
