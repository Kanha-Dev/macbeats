#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
complement_work=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-wallpaper-complements.XXXXXX")
trap 'rm -rf "$complement_work"' EXIT
complement_out="${1:-build/wallpaper-complements}"
python3 - "$complement_work" "$complement_out" <<'PYTHON'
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
(work/'Fixture.swift').write_bytes(pathlib.Path('scripts/test-wallpaper-complements.swift').read_bytes())
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in work.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -O -swift-version 6 "$complement_work"/*.swift -o "$complement_work/WallpaperComplements" -framework AppKit -framework QuartzCore -framework ImageIO -framework CoreImage -framework CoreText -framework MetalKit
mkdir -p "$complement_work/home"
CFFIXED_USER_HOME="$complement_work/home" "$complement_work/WallpaperComplements" "$complement_out"
