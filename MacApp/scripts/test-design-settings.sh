#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
design_settings_work=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-design-settings.XXXXXX")
trap 'rm -rf "$design_settings_work"' EXIT
design_settings_output="${1:-build/design-settings}"
mkdir -p "$design_settings_output" "$design_settings_work/home"
python3 - "$design_settings_work" "$design_settings_output" <<'PYTHON'
import hashlib,json,pathlib,re,sys
work,out=map(pathlib.Path,sys.argv[1:]);source=pathlib.Path('Sources/VerciClone')
parts=['import AppKit\n']
for filename,token in [('LyricRenderer.swift','enum LyricVisualStyle:'),('LyricRenderer.swift','enum BlueLockDesign:'),('LyricRomanizer.swift','enum LyricTextMode:'),('AmbientLightView.swift','enum AmbientAnimationMode:'),('AmbientLightView.swift','enum LightMotionVersion:')]:
 text=(source/filename).read_text();start=text.index(token);end=text.index('{',start)+1;depth=1
 while depth:depth+=(text[end]=='{')-(text[end]=='}');end+=1
 parts.append(text[start:end])
(work/'ValueEnums.swift').write_text('\n'.join(parts))
for name in ['AppSettings.swift','DisplayTopology.swift','LyricsModels.swift','LyricSourcePolicy.swift','TTMLLyricsParser.swift','QRCLyricsParser.swift','SuppliedLyricReadings.swift','BeatsDisplayRefresh.swift']:
 (work/name).write_bytes((source/name).read_bytes())
(work/'Fixture.swift').write_bytes(pathlib.Path('scripts/test-design-settings.swift').read_bytes())
settings_text=(work/'AppSettings.swift').read_text()
contracts={'removedVersionSetterAbsent':re.search(r'\bfunc\s+setMotionVersion\s*\(',settings_text) is None}
if not all(contracts.values()):raise SystemExit('Retired settings API remains: '+str(contracts))
(out/'source-contract.json').write_text(json.dumps(contracts,indent=2,sort_keys=True)+'\n')
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in work.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
swiftc -swift-version 6 "$design_settings_work"/*.swift -o "$design_settings_work/DesignSettingsTests" -framework AppKit
CFFIXED_USER_HOME="$design_settings_work/home" "$design_settings_work/DesignSettingsTests" "$design_settings_output"
