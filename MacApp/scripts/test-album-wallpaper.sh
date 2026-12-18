#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
album_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-album-wallpaper.XXXXXX")
trap 'rm -rf "$album_test_directory"' EXIT
album_output="${1:-build/album-wallpaper-tests}"
mkdir -p "$album_output" "$album_test_directory/home"
python3 - "$album_test_directory" <<'PY'
from pathlib import Path
import sys
out=Path(sys.argv[1]);parts=['import AppKit\n']
for name,declarations in {
 'LyricRenderer.swift':['enum LyricVisualStyle:','enum BlueLockDesign:'],
 'AmbientLightView.swift':['enum AmbientAnimationMode:','enum LightMotionVersion:'],
 'MacBeatsLockControls.swift':['struct LockControlsTheme {','enum LockControlsGeometry {'],
 'LockModeTransition.swift':['enum LockModeTransitionMath {'],
}.items():
 text=Path('Sources/VerciClone',name).read_text()
 for declaration in declarations:
  start=text.index(declaration);end=text.index('{',start)+1;depth=1
  while depth:depth+=(text[end]=='{')-(text[end]=='}');end+=1
  parts.append(text[start:end]+'\n')
(out/'ExactAlbumDeclarations.swift').write_text('\n'.join(parts))
PY
for album_source in LyricSceneWallpaper AppSettings DisplayTopology LyricRomanizer MacBeatsAppTheme MacBeatsThemeIllustration MacBeatsWallpaperLibrary MacBeatsAppearanceGalleries MacBeatsWallpaperStudio MacBeatsLyricModeView LyricsModels LyricSourcePolicy BeatsDisplayRefresh; do
    cp "Sources/VerciClone/$album_source.swift" "$album_test_directory/$album_source.swift"
done
for album_artwork_source in Sources/VerciClone/MacBeatsThemeArtwork*.swift(N); do
    cp "$album_artwork_source" "$album_test_directory/${album_artwork_source:t}"
done
cp scripts/test-album-wallpaper.swift "$album_test_directory/Fixture.swift"
python3 - "$album_test_directory" "$album_output" <<'PY'
import hashlib,json,pathlib,sys
source,out=map(pathlib.Path,sys.argv[1:])
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PY
swiftc -swift-version 6 "$album_test_directory"/*.swift -o "$album_test_directory/AlbumWallpaperTests" \
    -framework AppKit -framework SwiftUI -framework CoreText -framework ImageIO
CFFIXED_USER_HOME="$album_test_directory/home" "$album_test_directory/AlbumWallpaperTests" "$album_output"
