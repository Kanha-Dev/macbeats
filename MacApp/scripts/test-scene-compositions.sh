#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
composition_work=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-scene-compositions.XXXXXX")
trap 'rm -rf "$composition_work"' EXIT
composition_out="${1:-build/scene-compositions}"
python3 - "$composition_work" "$composition_out" <<'PYTHON'
import hashlib,json,pathlib,sys
work=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
parts=['import AppKit\n']
for filename,token in [('AppSettings.swift','enum LyricModeClockStyle:'),('AppSettings.swift','enum LyricModeWallpaper:'),('LockModeTransition.swift','enum LockModeTransitionMath')]:
 source=pathlib.Path('Sources/VerciClone',filename).read_text();start=source.index(token);end=source.index('{',start)+1;depth=1
 while depth:depth+=(source[end]=='{')-(source[end]=='}');end+=1
 parts.append(source[start:end])
(work/'SharedDeclarations.swift').write_text('\n'.join(parts))
files=['WordVisualMap.swift','LyricRenderer.swift','ConstellationRenderer.swift','RuntimeMetalView.swift','LyricBackdropArtwork.swift','LyricBackdropScene.swift','MacBeatsLockControls.swift','LumnDashboard.swift','LyricsModels.swift','LyricSourcePolicy.swift','LyricRomanizer.swift','MacBeatsLyricModeView.swift','LyricSceneWallpaper.swift']
for name in files:(work/name).write_bytes(pathlib.Path('Sources/VerciClone',name).read_bytes())
(work/'Fixture.swift').write_bytes(pathlib.Path('scripts/test-scene-compositions.swift').read_bytes())
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in work.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -swift-version 6 "$composition_work"/*.swift -o "$composition_work/SceneCompositions" -framework AppKit -framework QuartzCore -framework ImageIO -framework CoreImage -framework CoreText -framework MetalKit
mkdir -p "$composition_work/home"
CFFIXED_USER_HOME="$composition_work/home" "$composition_work/SceneCompositions" "$composition_out"
