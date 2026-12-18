#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
layer_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-lock-layering.XXXXXX")
trap 'rm -rf "$layer_directory"' EXIT
layer_output="${1:?Provide an explicit output directory}"
mkdir -p "$layer_output" "$layer_directory/home"
layer_sources=(BeatsDisplayRefresh WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView AmbientLightView LyricsModels AppSettings LyricRomanizer DisplayTopology LyricSourcePolicy ArtworkPalette LumnDashboard LiveLyricsPresentation LockScreenSpace OverlayController MacBeatsLockControls MacBeatsLyricModeView LyricSceneWallpaper LockModeTransition ImmersiveSceneLayout)
for layer_source in "${layer_sources[@]}"; do
    cp "Sources/VerciClone/$layer_source.swift" "$layer_directory/$layer_source.swift"
done
cp scripts/test-lock-layering.swift "$layer_directory/Fixture.swift"
python3 - "$layer_directory" "$layer_output" Sources/VerciClone/MacBeatsWindow.swift <<'PYTHON'
import ast,hashlib,json,pathlib,re,sys
source,output,window=map(pathlib.Path,sys.argv[1:])
text=window.read_text();mapping=re.search(r'private func styleIcon\(_ style: LyricVisualStyle\) -> String \{\s*(\[.*?\])\[style.rawValue\]',text).group(1)
(output/'settings-icons.json').write_text(json.dumps(ast.literal_eval(mapping.replace('[','{',1)[:-1]+'}'),indent=2)+'\n')
(output/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
swiftc -swift-version 5 "$layer_directory"/*.swift -o "$layer_directory/LockLayeringTests" -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
CFFIXED_USER_HOME="$layer_directory/home" "$layer_directory/LockLayeringTests" "$layer_output"
