#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
raster_audit_directory=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-raster-motion.XXXXXX")
trap 'rm -rf "$raster_audit_directory"' EXIT
raster_audit_output="${1:-build/raster-motion-audit}"
shift $(( $# > 0 ? 1 : 0 ))
mkdir -p "$raster_audit_directory/home" "$raster_audit_output"
for raster_audit_source in BeatsDisplayRefresh WordVisualMap LyricBackdropArtwork LyricBackdropScene LyricRenderer ConstellationRenderer RuntimeMetalView; do
    cp "Sources/VerciClone/$raster_audit_source.swift" "$raster_audit_directory/$raster_audit_source.swift"
done
cp scripts/test-raster-motion-audit.swift "$raster_audit_directory/Fixture.swift"
python3 - "$raster_audit_directory" "$raster_audit_output" <<'PYTHON'
import pathlib,hashlib,json,sys
source,out=map(pathlib.Path,sys.argv[1:])
original={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in source.glob('*.swift')}
p=source/'BeatsDisplayRefresh.swift';s=p.read_text()
marker='        lastCallbackMilliseconds = (ProcessInfo.processInfo.systemUptime - started) * 1000\n'
assert s.count(marker)==1
s=s.replace(marker,marker+'        if let view { RasterAuditTiming.didFrame?(view, lastCallbackMilliseconds, started) }\n')
p.write_text(s)
(out/'frozen-inputs.json').write_text(json.dumps({'productionSHA256':original,'instrumentedClockSHA256':hashlib.sha256(p.read_bytes()).hexdigest(),'scope':'Actual production callback cost measured before a fixture-only observer records stage labels. The render path and source files are unmodified.'},indent=2,sort_keys=True)+'\n')
PYTHON
swiftc -O -swift-version 6 "$raster_audit_directory"/*.swift -o "$raster_audit_directory/RasterMotionAudit" \
    -framework AppKit -framework MetalKit -framework CoreText -framework ImageIO
if [[ -n "${MACBEATS_RASTER_AUDIT_BUILD_ONLY:-}" ]]; then
    cp "$raster_audit_directory/RasterMotionAudit" "$MACBEATS_RASTER_AUDIT_BUILD_ONLY"
    exit 0
fi
CFFIXED_USER_HOME="$raster_audit_directory/home" "$raster_audit_directory/RasterMotionAudit" "$raster_audit_output" "$@"
