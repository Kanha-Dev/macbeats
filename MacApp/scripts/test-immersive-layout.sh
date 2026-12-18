#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
immersive_layout_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-immersive-layout.XXXXXX")
trap 'rm -rf "$immersive_layout_test_directory"' EXIT
immersive_layout_sources=(WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView AmbientLightView LyricsModels AppSettings LyricRomanizer DisplayTopology LyricSourcePolicy ArtworkPalette LumnDashboard LiveLyricsPresentation LockScreenSpace OverlayController MacBeatsLockControls MacBeatsLyricModeView LyricSceneWallpaper LockModeTransition ImmersiveSceneLayout)
for immersive_layout_source in "${immersive_layout_sources[@]}"; do
  cp "Sources/VerciClone/$immersive_layout_source.swift" "$immersive_layout_test_directory/$immersive_layout_source.swift"
done
cp scripts/test-immersive-layout.swift "$immersive_layout_test_directory/test-immersive-layout.swift"
immersive_layout_output="${1:-build/immersive-layout-tests}"
python3 - "$immersive_layout_test_directory" "$immersive_layout_output" <<'PYTHON'
import pathlib,hashlib,json,sys
source=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -O -swift-version 5 "$immersive_layout_test_directory"/*.swift -o "$immersive_layout_test_directory/ImmersiveLayoutTests" \
  -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
mkdir -p "$immersive_layout_test_directory/home"
CFFIXED_USER_HOME="$immersive_layout_test_directory/home" "$immersive_layout_test_directory/ImmersiveLayoutTests" "$immersive_layout_output"
