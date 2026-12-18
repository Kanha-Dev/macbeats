#!/bin/zsh
set -euo pipefail
theme_art_scripts="${0:A:h}"
cd "${theme_art_scripts:h}"
if [[ -n "${MACBEATS_THEME_SOURCE_ROOT:-}" ]]; then
  cd "$MACBEATS_THEME_SOURCE_ROOT"
fi
theme_art_fixture="${MACBEATS_THEME_FIXTURE_SWIFT:-${theme_art_scripts}/test-theme-illustrations.swift}"
theme_art_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-theme-illustrations.XXXXXX")
trap 'rm -rf "$theme_art_directory"' EXIT
python3 - "$theme_art_directory" <<'PY'
import pathlib,sys
out=pathlib.Path(sys.argv[1]);parts=['import AppKit\n']
for path,name in [('Sources/VerciClone/LyricRenderer.swift','enum LyricVisualStyle:'),('Sources/VerciClone/LyricRenderer.swift','enum BlueLockDesign:'),('Sources/VerciClone/AmbientLightView.swift','enum AmbientAnimationMode:'),('Sources/VerciClone/AmbientLightView.swift','enum LightMotionVersion:'),('Sources/VerciClone/LyricRomanizer.swift','enum LyricTextMode:')]:
    source=pathlib.Path(path).read_text();start=source.index(name);opening=source.index('{',start);end=opening+1;depth=1
    while depth:depth+=(source[end]=='{')-(source[end]=='}');end+=1
    parts.append(source[start:end]+'\n')
(out/'SharedDeclarations.swift').write_text('\n'.join(parts))
PY
for theme_art_source in AppSettings DisplayTopology MacBeatsAppTheme MacBeatsThemeIllustration LyricsModels LyricSourcePolicy; do
  cp "Sources/VerciClone/$theme_art_source.swift" "$theme_art_directory/$theme_art_source.swift"
done
for theme_art_source in Sources/VerciClone/MacBeatsThemeArtwork*.swift(N); do
  cp "$theme_art_source" "$theme_art_directory/${theme_art_source:t}"
done
cp "$theme_art_fixture" "$theme_art_directory/Fixture.swift"
theme_art_output="${1:-build/theme-illustrations-1.23}"
python3 - "$theme_art_directory" "$theme_art_output" <<'PY'
import hashlib,json,pathlib,sys
source=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
data={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')}
(out/'frozen-inputs.json').write_text(json.dumps(data,indent=2,sort_keys=True)+'\n')
PY
theme_art_flags=()
[[ ! -f "$theme_art_directory/MacBeatsThemeArtwork.swift" ]] || theme_art_flags+=(-D MACBEATS_ART_DIRECTION_122)
if python3 -c 'import pathlib,sys; sys.exit("enum BeatsThemeSurfaceAssets" not in pathlib.Path(sys.argv[1]).read_text())' "$theme_art_directory/MacBeatsAppTheme.swift"; then
  theme_art_flags+=(-D MACBEATS_CHARCOAL_THEME_122)
fi
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 "${theme_art_flags[@]}" "$theme_art_directory"/*.swift -o "$theme_art_directory/ThemeIllustrations" -framework AppKit -framework SwiftUI
python3 - "$theme_art_directory" <<'PY'
import hashlib,pathlib,sys
frozen=pathlib.Path(sys.argv[1]);root=pathlib.Path('Sources/VerciClone')
changed=[p.name for p in frozen.glob('*.swift') if (root/p.name).is_file() and hashlib.sha256(p.read_bytes()).digest()!=hashlib.sha256((root/p.name).read_bytes()).digest()]
if changed: raise SystemExit('Theme sources changed during fixture compilation; freeze and rerun: '+', '.join(changed))
PY
if [[ -n "${MACBEATS_THEME_BINARY_OUT:-}" ]]; then
  mkdir -p "${MACBEATS_THEME_BINARY_OUT:h}"
  cp "$theme_art_directory/ThemeIllustrations" "$MACBEATS_THEME_BINARY_OUT"
  python3 - "$MACBEATS_THEME_BINARY_OUT" "$theme_art_output" <<'PY'
import hashlib,json,pathlib,sys
binary=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2])
(out/'compiled-binary.json').write_text(json.dumps({'path':str(binary),'sha256':hashlib.sha256(binary.read_bytes()).hexdigest()},indent=2)+'\n')
PY
fi
if [[ "${MACBEATS_THEME_BUILD_ONLY:-0}" == "1" ]]; then
  print "Compiled native theme fixture; no UI execution"
  exit 0
fi
mkdir -p "$theme_art_directory/home"
CFFIXED_USER_HOME="$theme_art_directory/home" "$theme_art_directory/ThemeIllustrations" "$theme_art_output"
