#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
display_sharing_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-display-sharing.XXXXXX")
trap 'rm -rf "$display_sharing_directory"' EXIT
for display_sharing_source in AppSettings.swift DisplayTopology.swift LyricsModels.swift LyricSourcePolicy.swift TTMLLyricsParser.swift QRCLyricsParser.swift SuppliedLyricReadings.swift LyricRenderer.swift LyricRomanizer.swift AmbientLightView.swift; do
  cp "Sources/VerciClone/$display_sharing_source" "$display_sharing_directory/$display_sharing_source"
done
# Compile the actual settings/topology implementations with source-derived
# value enums, without starting any renderer or depending on artwork methods.
python3 - "$display_sharing_directory" <<'PY'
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
cp scripts/test-display-profile-sharing.swift "$display_sharing_directory/test-display-profile-sharing.swift"
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 "$display_sharing_directory"/AppSettings.swift "$display_sharing_directory"/DisplayTopology.swift \
  "$display_sharing_directory"/LyricsModels.swift "$display_sharing_directory"/LyricSourcePolicy.swift \
  "$display_sharing_directory"/TTMLLyricsParser.swift "$display_sharing_directory"/QRCLyricsParser.swift \
  "$display_sharing_directory"/SuppliedLyricReadings.swift "$display_sharing_directory"/ValueEnums.swift \
  "$display_sharing_directory"/test-display-profile-sharing.swift -o "$display_sharing_directory/DisplaySharingTests" -framework AppKit
mkdir -p "$display_sharing_directory/home"
CFFIXED_USER_HOME="$display_sharing_directory/home" "$display_sharing_directory/DisplaySharingTests"
