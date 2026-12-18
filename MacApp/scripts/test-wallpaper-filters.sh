#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
gallery_test_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-gallery-tests.XXXXXX")
trap 'rm -rf "$gallery_test_directory"' EXIT
# The fixture compiles the actual galleries, settings and complete native clock
# renderer. Exact small shared declarations are extracted from their owning
# files so no in-progress lyric/Metal renderer or full app build is involved.
python3 - "$gallery_test_directory" <<'PY'
import pathlib,sys
out=pathlib.Path(sys.argv[1]);parts=['import AppKit\n']
for path,names in {
'Sources/VerciClone/LyricRenderer.swift':['enum LyricVisualStyle:','enum BlueLockDesign:'],
'Sources/VerciClone/AmbientLightView.swift':['enum AmbientAnimationMode:','enum LightMotionVersion:'],
'Sources/VerciClone/MacBeatsLockControls.swift':['struct LockControlsTheme {','enum LockControlsGeometry {'],
'Sources/VerciClone/LockModeTransition.swift':['enum LockModeTransitionMath {'],
}.items():
 source=pathlib.Path(path).read_text()
 for name in names:
  start=source.index(name);opening=source.index('{',start);end=opening+1;depth=1
  while depth:depth+=(source[end]=='{')-(source[end]=='}');end+=1
  parts.append(source[start:end]+'\n')
(out/'ExactGalleryModelDeclarations.swift').write_text('\n'.join(parts))
PY
for gallery_source in LyricSceneWallpaper AppSettings DisplayTopology LyricRomanizer MacBeatsAppTheme MacBeatsThemeIllustration MacBeatsWallpaperLibrary MacBeatsAppearanceGalleries MacBeatsWallpaperStudio MacBeatsLyricModeView LyricsModels LyricSourcePolicy; do
  cp "Sources/VerciClone/$gallery_source.swift" "$gallery_test_directory/$gallery_source.swift"
done
for theme_artwork_source in Sources/VerciClone/MacBeatsThemeArtwork*.swift(N); do
  cp "$theme_artwork_source" "$gallery_test_directory/${theme_artwork_source:t}"
done
cp scripts/test-wallpaper-filters.swift "$gallery_test_directory/test-wallpaper-filters.swift"
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 "$gallery_test_directory"/*.swift -o "$gallery_test_directory/WallpaperFilters" \
  -framework AppKit -framework SwiftUI -framework CoreText -framework ImageIO
mkdir -p "$gallery_test_directory/home"
CFFIXED_USER_HOME="$gallery_test_directory/home" "$gallery_test_directory/WallpaperFilters" "${1:-build/wallpaper-filters}"
python3 - "$gallery_test_directory" "${1:-build/wallpaper-filters}" <<'PY'
import hashlib,json,pathlib,sys
frozen=pathlib.Path(sys.argv[1]);report=pathlib.Path(sys.argv[2])/'verification.json'
data=json.loads(report.read_text())
data['frozenSourceSHA256']={name:hashlib.sha256((frozen/(name+'.swift')).read_bytes()).hexdigest() for name in ['AppSettings','MacBeatsAppTheme','MacBeatsThemeIllustration','MacBeatsWallpaperLibrary','MacBeatsAppearanceGalleries','MacBeatsWallpaperStudio','MacBeatsLyricModeView','LyricSceneWallpaper']}
data['frozenSourceSHA256'].update({p.stem:hashlib.sha256(p.read_bytes()).hexdigest() for p in frozen.glob('MacBeatsThemeArtwork*.swift')})
report.write_text(json.dumps(data,indent=2)+'\n')
PY
