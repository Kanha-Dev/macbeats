#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
design_wiring_work=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-design-wiring.XXXXXX")
trap 'rm -rf "$design_wiring_work"' EXIT
design_wiring_output="${1:-build/design-wiring}"
mkdir -p "$design_wiring_output" "$design_wiring_work/home"
design_wiring_sources=(Sources/VerciClone/*.swift)
design_wiring_sources=("${(@)design_wiring_sources:#*/main.swift}")
cp "${design_wiring_sources[@]}" "$design_wiring_work/"
cp scripts/test-design-wiring.swift "$design_wiring_work/Fixture.swift"
python3 - "$design_wiring_work" "$design_wiring_output" <<'PYTHON'
import hashlib,json,pathlib,re,sys
work,out=map(pathlib.Path,sys.argv[1:])
settings_text=(work/'AppSettings.swift').read_text();window=(work/'MacBeatsWindow.swift').read_text();theme=(work/'MacBeatsAppTheme.swift').read_text()
contracts={'removedVersionSetterAbsent':re.search(r'\bfunc\s+setMotionVersion\s*\(',settings_text) is None,
 'removedVersionGalleryAbsent':'light-version-choice-' not in window and 'light-versions-gallery' not in window,
 'removedLightChoiceVersionPayloadAbsent':re.search(r'\b(?:var|let)\s+lightVersion\s*:',theme) is None,
 'removedArtworkVersionArgumentAbsent':re.search(r'\bvar\s+version\s*:\s*LightMotionVersion\s*\?',theme) is None}
if not all(contracts.values()):raise SystemExit('Retired version code remains: '+str(contracts))
(out/'source-contract.json').write_text(json.dumps(contracts,indent=2,sort_keys=True)+'\n')
(out/'frozen-inputs.json').write_text(json.dumps({p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in work.glob('*.swift')},indent=2,sort_keys=True)+'\n')
PYTHON
swiftc -swift-version 5 "$design_wiring_work"/*.swift -o "$design_wiring_work/DesignWiringTests" \
    -framework AppKit -framework SwiftUI -framework MetalKit -framework CoreText -framework ImageIO -framework CoreAudio -framework IOKit
if [[ -n "${MACBEATS_DESIGN_BINARY_OUT:-}" ]]; then
    mkdir -p "${MACBEATS_DESIGN_BINARY_OUT:h}"
    cp "$design_wiring_work/DesignWiringTests" "$MACBEATS_DESIGN_BINARY_OUT"
fi
if [[ "${MACBEATS_DESIGN_BUILD_ONLY:-0}" == "1" ]]; then
    print "Compiled complete native design wiring fixture; no UI/GPU execution"
    exit 0
fi
CFFIXED_USER_HOME="$design_wiring_work/home" MAC_BEATS_FIXTURE_HOME="$design_wiring_work/home" "$design_wiring_work/DesignWiringTests" "$design_wiring_output"
