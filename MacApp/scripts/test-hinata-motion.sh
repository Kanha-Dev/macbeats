#!/bin/zsh
set -euo pipefail
hinata_scripts="${0:A:h}"
cd "${hinata_scripts:h}"
hinata_out="${1:-build/hinata-motion-1.37}"
hinata_work=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-hinata.XXXXXX")
trap 'rm -rf "$hinata_work"' EXIT
python3 - "$hinata_work" "$hinata_out" <<'PY'
import hashlib,json,pathlib,sys
work=pathlib.Path(sys.argv[1]);out=pathlib.Path(sys.argv[2]);out.mkdir(parents=True,exist_ok=True)
settings=pathlib.Path('Sources/VerciClone/AppSettings.swift').read_text();parts=['import AppKit\n']
for token in ['enum MacBeatsAppTheme:']:
    start=settings.index(token);i=settings.index('{',start);end=i+1;depth=1
    while depth: depth+=(settings[end]=='{')-(settings[end]=='}');end+=1
    parts.append(settings[start:end])
(work/'Support.swift').write_text('\n'.join(parts))
for name in ['MacBeatsThemeArtworkSportsClicks.swift','MacBeatsThemeArtworkHinata.swift']:
    (work/name).write_bytes(pathlib.Path('Sources/VerciClone',name).read_bytes())
(work/'Fixture.swift').write_bytes(pathlib.Path('scripts/test-hinata-motion.swift').read_bytes())
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in work.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PY
swiftc -swift-version 6 "$hinata_work"/*.swift -o "$hinata_work/HinataMotion" \
  -framework AppKit -framework ImageIO -framework AVFoundation -framework CoreVideo
python3 - "$hinata_work" <<'PY'
import pathlib,sys
work=pathlib.Path(sys.argv[1])
for p in work.glob('MacBeatsThemeArtwork*.swift'):
    if p.read_bytes()!=pathlib.Path('Sources/VerciClone',p.name).read_bytes():
        raise SystemExit('Hinata source changed during compilation: '+p.name)
PY
if [[ -n "${MACBEATS_HINATA_BINARY_OUT:-}" ]]; then
  mkdir -p "${MACBEATS_HINATA_BINARY_OUT:h}"
  cp "$hinata_work/HinataMotion" "$MACBEATS_HINATA_BINARY_OUT"
fi
mkdir -p "$hinata_work/home"
CFFIXED_USER_HOME="$hinata_work/home" "$hinata_work/HinataMotion" "$hinata_out"
