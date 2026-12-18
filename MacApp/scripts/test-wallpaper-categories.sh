#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
wallpaper_category_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-wallpaper-category.XXXXXX")
trap 'rm -rf "$wallpaper_category_directory"' EXIT
for wallpaper_category_source in AppSettings.swift DisplayTopology.swift LyricsModels.swift LyricSourcePolicy.swift TTMLLyricsParser.swift QRCLyricsParser.swift SuppliedLyricReadings.swift LyricRenderer.swift LyricRomanizer.swift AmbientLightView.swift; do
  cp "Sources/VerciClone/$wallpaper_category_source" "$wallpaper_category_directory/$wallpaper_category_source"
done
# Compile the actual settings/topology implementations with source-derived
# value enums, without starting any renderer or depending on artwork methods.
python3 - "$wallpaper_category_directory" <<'PY'
from pathlib import Path
import sys
root=Path(sys.argv[1])
def declaration(file,name):
    source=(root/file).read_text();start=source.index('enum '+name+':');opening=source.index('{',start);depth=1;end=opening+1
    while depth:
        depth += (source[end]=='{')-(source[end]=='}');end += 1
    return source[start:end]
types=[('LyricRenderer.swift','LyricVisualStyle'),('LyricRenderer.swift','BlueLockDesign'),('LyricRomanizer.swift','LyricTextMode'),('AmbientLightView.swift','AmbientAnimationMode'),('AmbientLightView.swift','LightMotionVersion')]
(root/'ValueEnums.swift').write_text('import AppKit\n'+'\n\n'.join(declaration(file,name) for file,name in types)+'\n')
PY
cp scripts/test-wallpaper-categories.swift "$wallpaper_category_directory/test-wallpaper-categories.swift"
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 "$wallpaper_category_directory"/AppSettings.swift "$wallpaper_category_directory"/DisplayTopology.swift \
  "$wallpaper_category_directory"/LyricsModels.swift "$wallpaper_category_directory"/LyricSourcePolicy.swift \
  "$wallpaper_category_directory"/TTMLLyricsParser.swift "$wallpaper_category_directory"/QRCLyricsParser.swift \
  "$wallpaper_category_directory"/SuppliedLyricReadings.swift "$wallpaper_category_directory"/ValueEnums.swift \
  "$wallpaper_category_directory"/test-wallpaper-categories.swift -o "$wallpaper_category_directory/WallpaperCategoryTests" -framework AppKit
mkdir -p "$wallpaper_category_directory/home"
CFFIXED_USER_HOME="$wallpaper_category_directory/home" "$wallpaper_category_directory/WallpaperCategoryTests"
