#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
bitmap_work=$(mktemp -d "${TMPDIR:-/tmp}/mac-beats-bitmap-uploads.XXXXXX")
trap 'rm -rf "$bitmap_work"' EXIT
bitmap_output="${1:-build/render-quality-1.9/bitmap-uploads}"
mkdir -p "$bitmap_output" "$bitmap_work/home"
python3 - "$bitmap_work" "$bitmap_output" <<'PYTHON'
from pathlib import Path
import hashlib
import json
import sys

work, output = map(Path, sys.argv[1:])
source = Path('Sources/VerciClone')
inputs = {}
for name in ['RuntimeMetalView.swift', 'BeatsDisplayRefresh.swift']:
    path = source / name
    inputs[name] = hashlib.sha256(path.read_bytes()).hexdigest()
    (work / name).write_bytes(path.read_bytes())
renderer = source / 'LyricRenderer.swift'
text = renderer.read_text()
parts = ['import AppKit\nimport CoreText\n']
for declaration in ['enum LyricRenderQuality {', 'enum LyricVisualStyle:']:
    start = text.index(declaration)
    end = text.index('{', start) + 1
    depth = 1
    while depth:
        depth += (text[end] == '{') - (text[end] == '}')
        end += 1
    parts.append(text[start:end])
(work / 'SharedDeclarations.swift').write_text('\n'.join(parts))
inputs['LyricRenderer.swift'] = hashlib.sha256(renderer.read_bytes()).hexdigest()
fixture = Path('scripts/test-bitmap-uploads.swift')
(work / 'Fixture.swift').write_bytes(fixture.read_bytes())
inputs[fixture.name] = hashlib.sha256(fixture.read_bytes()).hexdigest()
# Private access lives only in this frozen test copy, never in the app.
with (work / 'RuntimeMetalView.swift').open('a') as file:
    file.write('''
@MainActor final class BitmapUploadWeakTexture {
    weak var texture: (any MTLTexture)?
    init(_ texture: any MTLTexture) { self.texture = texture }
}
extension RuntimeMetalView {
    func bitmapUploadTestBytes() -> Data? {
        guard let texture = imageTexture else { return nil }
        var bytes = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
        texture.getBytes(&bytes, bytesPerRow: texture.width * 4,
            from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        return Data(bytes)
    }
    func bitmapUploadTestBounds() -> [ObjectIdentifier: CGRect] { uploadedContentBounds }
    func bitmapUploadTestReaderCount() -> Int { textureReaders.values.reduce(0, +) }
    func bitmapUploadTestWeakTexture() -> BitmapUploadWeakTexture { BitmapUploadWeakTexture(imageTexture!) }
    func bitmapUploadTestHold(_ event: any MTLSharedEvent, value: UInt64) -> Bool {
        guard let texture = imageTexture, let device,
              let command = commandQueue?.makeCommandBuffer() else { return false }
        let row = ((texture.width * 4 + 255) / 256) * 256
        guard let destination = device.makeBuffer(length: row * texture.height, options: .storageModeShared) else { return false }
        command.encodeWaitForEvent(event, value: value)
        guard let encoder = command.makeBlitCommandEncoder() else { return false }
        encoder.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1),
            to: destination, destinationOffset: 0, destinationBytesPerRow: row,
            destinationBytesPerImage: row * texture.height)
        encoder.endEncoding()
        retainSourceTextureUntilCompletion(texture, command: command)
        command.commit()
        return true
    }
}
''')
(output / 'frozen-inputs.json').write_text(json.dumps(inputs, indent=2, sort_keys=True) + '\n')
PYTHON
swiftc -swift-version 6 -O "$bitmap_work/SharedDeclarations.swift" "$bitmap_work/BeatsDisplayRefresh.swift" \
    "$bitmap_work/RuntimeMetalView.swift" "$bitmap_work/Fixture.swift" -o "$bitmap_work/BitmapUploadProof" \
    -framework AppKit -framework MetalKit -framework CoreText -framework QuartzCore -framework CryptoKit
CFFIXED_USER_HOME="$bitmap_work/home" "$bitmap_work/BitmapUploadProof" "$bitmap_output"
