#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
entry_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-mode-entry.XXXXXX")
trap 'rm -rf "$entry_directory"' EXIT
entry_sources=(WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView AmbientLightView LyricsModels AppSettings LyricRomanizer DisplayTopology LyricSourcePolicy ArtworkPalette LumnDashboard LiveLyricsPresentation LockScreenSpace OverlayController MacBeatsLockControls MacBeatsLyricModeView LyricSceneWallpaper LockModeTransition ImmersiveSceneLayout BeatsDisplayRefresh)
for entry_source in "${entry_sources[@]}"; do
    cp "Sources/VerciClone/$entry_source.swift" "$entry_directory/$entry_source.swift"
done
cp scripts/test-lyric-mode-entry-clipping.swift "$entry_directory/Fixture.swift"
entry_output="${1:-build/lyric-mode-entry-clipping}"
mkdir -p "$entry_output" "$entry_directory/home"
python3 - "$entry_directory" "$entry_output" <<'PYTHON'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:])
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
swiftc -O -whole-module-optimization -D MAC_BEATS_RENDER_FIXTURE -swift-version 5 "$entry_directory"/*.swift -o "$entry_directory/EntryClippingTests" \
    -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO
CFFIXED_USER_HOME="$entry_directory/home" "$entry_directory/EntryClippingTests" "$entry_output"
if [[ -z "${ENTRY_STYLE:-}" ]]; then
    for entry_style in Simple Naruto; do
        CFFIXED_USER_HOME="$entry_directory/home" ENTRY_STYLE="$entry_style" ENTRY_MIXED=1 \
            "$entry_directory/EntryClippingTests" "$entry_output/mixed-${entry_style:l}"
    done
    CFFIXED_USER_HOME="$entry_directory/home" ENTRY_STYLE=Spotlight ENTRY_CLOCKY=0.84 \
        "$entry_directory/EntryClippingTests" "$entry_output/default-clock-spotlight"
fi
