#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
wallpaper_variant_work=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-wallpaper-variants.XXXXXX")
trap 'rm -rf "$wallpaper_variant_work"' EXIT
wallpaper_variant_out="${1:-build/wallpaper-variants}"
python3 - "$wallpaper_variant_work" "$wallpaper_variant_out" <<'PYTHON'
import hashlib,json,pathlib,sys
work=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
parts=['import AppKit\n']
for name,token in [('LyricRenderer.swift','enum LyricVisualStyle:'),('AppSettings.swift','enum LyricModeClockStyle:')]:
 source=pathlib.Path('Sources/VerciClone',name).read_text();start=source.index(token);end=source.index('{',start)+1;depth=1
 while depth:depth+=(source[end]=='{')-(source[end]=='}');end+=1
 parts.append(source[start:end])
(work/'Declarations.swift').write_text('\n'.join(parts))
for src,dst in [('Sources/VerciClone/LyricSceneWallpaper.swift','LyricSceneWallpaper.swift'),('scripts/test-wallpaper-variants.swift','Fixture.swift')]:
 (work/dst).write_bytes(pathlib.Path(src).read_bytes())
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in work.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
refresh_clock_sources=()
[[ ! -f Sources/VerciClone/BeatsDisplayRefresh.swift ]] || refresh_clock_sources+=(Sources/VerciClone/BeatsDisplayRefresh.swift)
swiftc "${refresh_clock_sources[@]}" -O -swift-version 6 -parse-as-library "$wallpaper_variant_work"/*.swift -o "$wallpaper_variant_work/WallpaperVariants" -framework AppKit -framework QuartzCore -framework ImageIO
"$wallpaper_variant_work/WallpaperVariants" "$wallpaper_variant_out"
