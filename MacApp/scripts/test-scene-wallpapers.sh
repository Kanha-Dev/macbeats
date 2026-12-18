#!/bin/zsh
set -euo pipefail
scene_scripts="${0:A:h}"
cd "${MACBEATS_SCENE_SOURCE_ROOT:-${scene_scripts:h}}"
scene_work=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-scene-wallpapers.XXXXXX")
trap 'rm -rf "$scene_work"' EXIT
scene_out="${1:-build/scene-wallpapers}"
cp "$scene_scripts/test-scene-wallpapers.swift" "$scene_work/Fixture.swift"
python3 - "$scene_work" "$scene_out" <<'PYTHON'
import hashlib,json,pathlib,sys
work=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
parts=['import AppKit\n']
for filename,token in [('LyricRenderer.swift','enum LyricVisualStyle:'),('AppSettings.swift','enum LyricModeClockStyle:'),('AppSettings.swift','enum LyricModeWallpaper:'),('MacBeatsLockControls.swift','struct LockControlsTheme'),('MacBeatsLockControls.swift','enum LockControlsGeometry'),('LockModeTransition.swift','enum LockModeTransitionMath')]:
 source=pathlib.Path('Sources/VerciClone',filename).read_text();start=source.index(token);end=source.index('{',start)+1;depth=1
 while depth:depth+=(source[end]=='{')-(source[end]=='}');end+=1
 parts.append(source[start:end])
(work/'SharedDeclarations.swift').write_text('\n'.join(parts))
files=['MacBeatsLyricModeView.swift']
scene=pathlib.Path('Sources/VerciClone/LyricSceneWallpaper.swift')
if scene.exists():
 files+=['LyricSceneWallpaper.swift']
 if 'LyricBackdropArtwork' in scene.read_text():files+=['LyricBackdropArtwork.swift']
for name in files:(work/name).write_bytes(pathlib.Path('Sources/VerciClone',name).read_bytes())
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in work.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
scene_flags=()
[[ -z "${MACBEATS_SCENE_LEGACY:-}" ]] || scene_flags+=(-D MACBEATS_SCENE_LEGACY)
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 "${scene_flags[@]}" "$scene_work"/*.swift -o "$scene_work/SceneWallpapers" \
 -framework AppKit -framework QuartzCore -framework ImageIO -framework CoreImage -framework CoreText
if [[ -n "${MACBEATS_SCENE_BINARY_OUT:-}" ]]; then
 mkdir -p "${MACBEATS_SCENE_BINARY_OUT:h}";cp "$scene_work/SceneWallpapers" "$MACBEATS_SCENE_BINARY_OUT"
fi
mkdir -p "$scene_work/home"
CFFIXED_USER_HOME="$scene_work/home" "$scene_work/SceneWallpapers" "$scene_out"
