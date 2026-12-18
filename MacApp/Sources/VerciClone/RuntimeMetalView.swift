import AppKit
import Metal
import MetalKit
import simd

/// The lens is compiled at runtime, so building this app needs the Swift command
/// line tools but does not require Xcode or the standalone Metal compiler.
@MainActor
final class RuntimeMetalView: MTKView, MTKViewDelegate {
    private var commandQueue: MTLCommandQueue?
    private var renderPipeline: MTLRenderPipelineState?
    private var imageTexture: MTLTexture?
    private var textureLoader: MTKTextureLoader?
    private var fallbackImage: CGImage?
    private var fallbackView: NSImageView?
    private var animatedTime = 0.0
    private var lastAnimationTick = ProcessInfo.processInfo.systemUptime
    private var animationEnabled = false
    private var uniforms = LensUniforms()
    private var displayScale: CGFloat = 1
    private weak var renderingScreen: NSScreen?
    private var uploadPool: [MTLTexture] = []
    private var uploadedContentBounds: [ObjectIdentifier: CGRect] = [:]
    private var textureReaders: [ObjectIdentifier: Int] = [:]
    private struct TextureLifetime: @unchecked Sendable {
        private let texture: MTLTexture
        init(_ texture: MTLTexture) { self.texture = texture }
    }
    private var sourceRetirementRequested = false
    private(set) var sourceResourceRetirements = 0
    private(set) var textureAllocations = 0
    private(set) var skippedBusyUploads = 0
    private(set) var uploadedPixels = 0
    private(set) var lastUploadPixels = 0
    var uploadTexturePoolSize: Int { uploadPool.count }

    var hasMetalRenderer: Bool { renderPipeline != nil }
    private(set) var textureUploadPath = "none"
    var sourcePixelSize: CGSize {
        if let imageTexture { return CGSize(width: imageTexture.width, height: imageTexture.height) }
        if let fallbackImage { return CGSize(width: fallbackImage.width, height: fallbackImage.height) }
        return .zero
    }

    override init(frame frameRect: NSRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device ?? MTLCreateSystemDefaultDevice())
        configure()
    }

    convenience init(frame frameRect: NSRect) {
        self.init(frame: frameRect, device: MTLCreateSystemDefaultDevice())
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        updateDisplayRefreshRate()
        NotificationCenter.default.addObserver(self, selector: #selector(displayRateChanged), name: NSWindow.didChangeScreenNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(displayRateChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        enableSetNeedsDisplay = false
        // The parent supplies the physical screen scale, including lock-space
        // windows whose NSWindow backing properties can incorrectly stay at 1x.
        autoResizeDrawable = false
        isPaused = true

        guard let device else { isPaused = true; return }
        commandQueue = device.makeCommandQueue()
        textureLoader = MTKTextureLoader(device: device)
        do {
            let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "lyricVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "lyricLens")
            descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
            let attachment = descriptor.colorAttachments[0]!
            attachment.isBlendingEnabled = true
            // Core Graphics provides premultiplied image data.
            attachment.sourceRGBBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            renderPipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            delegate = self
        } catch {
            NSLog("Verci renderer: runtime Metal unavailable, using native text: %@", error.localizedDescription)
            isPaused = true
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); updateDisplayRefreshRate() }
    @objc private func displayRateChanged(_ note: Notification) {
        if note.name == NSApplication.didChangeScreenParametersNotification || (note.object as? NSWindow) === window { updateDisplayRefreshRate() }
    }
    func setRenderingScreen(_ screen: NSScreen) { renderingScreen = screen; updateDisplayRefreshRate() }
    private func updateDisplayRefreshRate() {
        preferredFramesPerSecond = BeatsRefreshRatePolicy.framesPerSecond(hardwareMaximum: renderingScreen?.maximumFramesPerSecond ?? BeatsRefreshRatePolicy.hardwareMaximum(for: self))
    }

    func setDisplayScale(_ scale: CGFloat) {
        displayScale = LyricRenderQuality.scale(scale)
        layer?.contentsScale = displayScale
        let pixels = LyricRenderQuality.pixelSize(bounds: bounds.size, scale: displayScale)
        if drawableSize != pixels { drawableSize = pixels }
    }

    override func layout() {
        super.layout()
        setDisplayScale(displayScale)
    }

    func setImage(_ image: CGImage) {
        cancelSourceResourceRetirement()
        fallbackImage = image
        if hasMetalRenderer, installNativeBitmap(image) {
            if isPaused && window?.isVisible == true { draw() }
            return
        }
        guard let textureLoader, hasMetalRenderer else {
            let imageView: NSImageView
            if let fallbackView { imageView = fallbackView }
            else {
                imageView = NSImageView(frame: bounds)
                imageView.autoresizingMask = [.width, .height]
                imageView.imageScaling = .scaleAxesIndependently
                imageView.imageFrameStyle = .none
                addSubview(imageView)
                fallbackView = imageView
            }
            imageView.image = NSImage(cgImage: image, size: bounds.size)
            return
        }
        do {
            imageTexture = try textureLoader.newTexture(cgImage: image, options: [
                .SRGB: false,
                .origin: MTKTextureLoader.Origin.bottomLeft,
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue)
            ])
            uniforms.motion.y = 0
            textureUploadPath = "MTKTextureLoader"
            if isPaused && window?.isVisible == true { draw() }
        } catch {
            NSLog("Verci renderer: texture upload failed: %@", error.localizedDescription)
        }
    }

    /// Upload the reusable drawing buffer without constructing a CGImage. A
    /// bounded pool avoids writing pixels still sampled by an in-flight frame.
    /// An optional source-pixel CGContext rectangle promises that all pixels
    /// outside it are clear; callers without that guarantee upload in full.
    func setBitmap(_ bitmap: CGContext, contentBounds: CGRect? = nil) -> Bool {
        cancelSourceResourceRetirement()
        let order = bitmap.bitmapInfo.intersection(.byteOrderMask)
        guard hasMetalRenderer, bitmap.bitsPerComponent == 8, bitmap.bitsPerPixel == 32,
              bitmap.alphaInfo == .premultipliedLast,
              order == .byteOrderDefault || order == .byteOrder32Big,
              bitmap.colorSpace?.model == .rgb, let bytes = bitmap.data,
              installNativePixels(bytes, width: bitmap.width, height: bitmap.height,
                  bytesPerRow: bitmap.bytesPerRow, contentBounds: contentBounds) else { return false }
        fallbackImage = nil
        if isPaused && window?.isVisible == true { draw() }
        return true
    }

    /// CoreText already produced premultiplied sRGB RGBA pixels. Loading that
    /// bitmap through MTKTextureLoader again converts/copies a full Retina
    /// canvas. Upload it directly; the shader handles its row orientation.
    private func installNativeBitmap(_ image: CGImage) -> Bool {
        let order = image.bitmapInfo.intersection(.byteOrderMask)
        guard image.width > 1600, image.bitsPerComponent == 8, image.bitsPerPixel == 32,
              image.alphaInfo == .premultipliedLast,
              order == .byteOrderDefault || order == .byteOrder32Big,
              image.colorSpace?.model == .rgb,
              let data = image.dataProvider?.data,
              CFDataGetLength(data) >= image.bytesPerRow * image.height,
              let bytes = CFDataGetBytePtr(data) else { return false }
        return installNativePixels(bytes, width: image.width, height: image.height, bytesPerRow: image.bytesPerRow)
    }

    private func installNativePixels(_ bytes: UnsafeRawPointer, width: Int, height: Int, bytesPerRow: Int,
                                    contentBounds: CGRect? = nil) -> Bool {
        guard let device else { return false }
        if uploadPool.first.map({ $0.width != width || $0.height != height }) == true {
            uploadPool.removeAll(keepingCapacity: true)
            uploadedContentBounds.removeAll(keepingCapacity: true)
        }
        let texture: MTLTexture
        if let free = uploadPool.first(where: { textureReaders[ObjectIdentifier($0), default: 0] == 0 }) { texture = free }
        else if uploadPool.count < 3 {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                width: width, height: height, mipmapped: false)
            descriptor.storageMode = .shared; descriptor.usage = .shaderRead
            guard let created = device.makeTexture(descriptor: descriptor) else { return false }
            texture = created; uploadPool.append(created); textureAllocations += 1
        } else {
            // Preserve the previous composed frame under exceptional GPU
            // backpressure instead of allocating an unbounded texture chain.
            skippedBusyUploads += 1; return true
        }
        let full = CGRect(x: 0, y: 0, width: width, height: height)
        let current: CGRect
        if let bounds = contentBounds, bounds.minX.isFinite, bounds.minY.isFinite,
           bounds.width.isFinite, bounds.height.isFinite {
            // The raster is fully cleared before drawing and clipped to this
            // rectangle. Pad its integral pixel bounds for edge antialiasing.
            let clipped = bounds.standardized.insetBy(dx: -2, dy: -2).integral.intersection(full)
            // CGContext coordinates are bottom-up; its raw memory rows are
            // top-first, which is also the texture replacement orientation.
            current = clipped.isNull ? .null : CGRect(x: clipped.minX, y: CGFloat(height) - clipped.maxY,
                width: clipped.width, height: clipped.height)
        } else { current = full }
        let key = ObjectIdentifier(texture)
        // Each pooled texture owns a different previous frame. Upload both
        // areas so moved or disappearing text cannot leave stale pixels.
        // New textures always receive a complete initialization.
        let changed = uploadedContentBounds[key].map { $0.union(current).intersection(full) } ?? full
        if !changed.isNull && !changed.isEmpty {
            let x = Int(changed.minX), y = Int(changed.minY)
            let region = MTLRegionMake2D(x, y, Int(changed.width), Int(changed.height))
            texture.replace(region: region, mipmapLevel: 0,
                withBytes: bytes.advanced(by: y * bytesPerRow + x * 4), bytesPerRow: bytesPerRow)
            lastUploadPixels = region.size.width * region.size.height
            uploadedPixels += lastUploadPixels
        } else { lastUploadPixels = 0 }
        uploadedContentBounds[key] = current
        imageTexture = texture
        uniforms.motion.y = 1
        textureUploadPath = "Direct RGBA"
        return true
    }

    func setLens(style: LyricVisualStyle, progress: Double, opacity: Double, transition: Double, centerY: Double, centerX: Double = 0.484375, motion: Double = 1, continuousTextMotion: Bool = false) {
        guard !style.usesNativeScene else { setAnimationEnabled(false); return }
        uniforms.animation.x = Float(style.rendererIndex)
        uniforms.animation.z = Float(min(1, max(0, progress)))
        uniforms.animation.w = Float(min(1, max(0, opacity)))
        uniforms.geometry.z = Float(min(1, max(0, transition)))
        uniforms.geometry.w = Float(centerY)
        uniforms.motion.x = Float(motion.isFinite ? min(1, max(0, motion)) : 0)
        uniforms.motion.z = continuousTextMotion ? 1 : 0
        uniforms.motion.w = Float(centerX)
    }

    func setAnimationEnabled(_ enabled: Bool) {
        let enabled = enabled && hasMetalRenderer
        guard enabled != animationEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if animationEnabled { animatedTime += max(0, now - lastAnimationTick) }
        lastAnimationTick = now
        animationEnabled = enabled
        isPaused = !enabled
    }

    /// A retired native-style handoff owns its own immutable outgoing image.
    /// Keep upload sources alive until queued completion bookkeeping has also
    /// finished, so ObjectIdentifier keys cannot outlive their textures.
    func retireSourceResourcesWhenIdle() {
        sourceRetirementRequested = true
        retireSourceResourcesIfIdle()
    }

    func cancelSourceResourceRetirement() { sourceRetirementRequested = false }

    private func retireSourceResourcesIfIdle() {
        guard sourceRetirementRequested, textureReaders.isEmpty else { return }
        sourceRetirementRequested = false
        guard imageTexture != nil || !uploadPool.isEmpty || fallbackImage != nil || fallbackView?.image != nil else { return }
        imageTexture = nil
        uploadPool.removeAll()
        uploadedContentBounds.removeAll()
        fallbackImage = nil
        fallbackView?.image = nil
        textureUploadPath = "none"
        releaseDrawables()
        sourceResourceRetirements += 1
    }

    func renderSnapshot(width: Int, height: Int, background: NSColor) -> CGImage? {
        guard let device, let renderPipeline, let imageTexture,
              let command = commandQueue?.makeCommandBuffer() else { return fallbackImage }
        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                         width: width, height: height, mipmapped: false)
        textureDescriptor.usage = [.renderTarget, .shaderRead]
        textureDescriptor.storageMode = .shared
        guard let output = device.makeTexture(descriptor: textureDescriptor) else { return nil }
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = output
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        let bg = background.usingColorSpace(.sRGB) ?? .clear
        descriptor.colorAttachments[0].clearColor = MTLClearColorMake(bg.redComponent, bg.greenComponent,
                                                                    bg.blueComponent, bg.alphaComponent)
        guard let encoder = command.makeRenderCommandEncoder(descriptor: descriptor) else { return nil }
        var snapshotUniforms = uniforms
        snapshotUniforms.geometry.x = Float(width)
        snapshotUniforms.geometry.y = Float(height)
        encoder.setRenderPipelineState(renderPipeline)
        encoder.setFragmentTexture(imageTexture, index: 0)
        encoder.setFragmentBytes(&snapshotUniforms, length: MemoryLayout<LensUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        output.getBytes(&pixels, bytesPerRow: width * 4,
                        from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bitmap = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: colorSpace, bitmapInfo: bitmap, provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let renderPipeline, let texture = imageTexture,
              let descriptor = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let command = commandQueue?.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: descriptor) else { return }

        let now = ProcessInfo.processInfo.systemUptime
        if animationEnabled { animatedTime += max(0, now - lastAnimationTick) }
        lastAnimationTick = now
        uniforms.animation.y = Float(animatedTime)
        uniforms.geometry.x = Float(max(1, drawableSize.width))
        uniforms.geometry.y = Float(max(1, drawableSize.height))
        encoder.setRenderPipelineState(renderPipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<LensUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        retainSourceTextureUntilCompletion(texture, command: command)
        command.present(drawable)
        command.commit()
    }

    private func retainSourceTextureUntilCompletion(_ texture: MTLTexture, command: MTLCommandBuffer) {
        let key = ObjectIdentifier(texture)
        textureReaders[key, default: 0] += 1
        // Only ownership crosses the completion thread. All texture access and
        // reader-map mutation remain with Metal or the main actor respectively.
        let lifetime = TextureLifetime(texture)
        command.addCompletedHandler { [weak self, lifetime] _ in
            Task { @MainActor [weak self, lifetime] in
                guard let self else { return }
                // Resize can remove the old pool while this bookkeeping task
                // is still queued. Keep the object behind its identifier alive
                // until that identifier has been removed from the reader map.
                withExtendedLifetime(lifetime) {
                    let remaining = self.textureReaders[key, default: 1] - 1
                    if remaining <= 0 { self.textureReaders.removeValue(forKey: key) }
                    else { self.textureReaders[key] = remaining }
                    self.retireSourceResourcesIfIdle()
                }
            }
        }
    }

    private struct LensUniforms {
        // style, elapsed time, active-word fraction, overall opacity
        var animation = SIMD4<Float>(2, 0, 0, 1)
        // drawable width, drawable height, transition completion, lens center Y
        var geometry = SIMD4<Float>(1600, 900, 1, 0.445)
        var motion = SIMD4<Float>(1, 0, 0, 0)
    }

    private static let shaderSource = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct Raster { float4 position [[position]]; float2 uv; };
    struct LensUniforms { float4 animation; float4 geometry; float4 motion; };

    vertex Raster lyricVertex(uint id [[vertex_id]]) {
        float2 p[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
        Raster out;
        out.position = float4(p[id], 0.0, 1.0);
        out.uv = (p[id] + 1.0) * 0.5;
        return out;
    }

    fragment float4 lyricLens(Raster in [[stage_in]], texture2d<float> artwork [[texture(0)]],
                               constant LensUniforms &u [[buffer(0)]]) {
        constexpr sampler s(coord::normalized, address::clamp_to_zero, filter::linear);
        const float aspect = u.geometry.x / max(1.0, u.geometry.y);
        const float time = u.animation.y;
        const float style = u.animation.x;
        float2 source = in.uv;
        float2 center = float2(u.motion.w, u.geometry.w);
        float2 p = (source - center) * float2(aspect, 1.0);

        if (style < 0.5) {
            // A slow, projected plane: the whole wall of words drifts together.
            float roll = sin(time * 0.19) * 0.035 * u.motion.x;
            float c = cos(roll), d = sin(roll);
            float2 q = float2(c * p.x - d * p.y, d * p.x + c * p.y);
            float pitch = sin(time * 0.26) * 0.34 * u.motion.x;
            float yaw = cos(time * 0.21) * 0.13 * u.motion.x;
            float depth = 1.0 + q.y * pitch + q.x * yaw;
            q *= depth;
            q.x += sin(time * 0.23) * 0.013 * u.motion.x;
            q.y += cos(time * 0.18) * 0.008 * u.motion.x;
            source = q / float2(aspect, 1.0) + center;
        } else if (style < 2.5) {
            // Inverse convex-lens mapping. Applying it to the entire text image
            // curves glyphs, word widths, and the highlight as one surface.
            float2 lens = p / 0.35;
            float radius = lens.x * lens.x * 0.04 + lens.y * lens.y * 0.38;
            float scale = 0.76 + radius;
            float2 q = lens * scale * 0.35;
            q.x += sin(time * 0.21) * 0.0025 * u.motion.x;
            source = q / float2(aspect, 1.0) + center;
        }

        if (u.motion.y > 0.5) source.y = 1.0-source.y;
        float4 color = artwork.sample(s, source);
        // The continuous display-rate path already interpolates the full word geometry.
        // Restarting the legacy trailing exposure on rapid words causes a blur
        // discontinuity even when the visible positions are preserved.
        float moving = (1.0-u.geometry.z)*(1.0-u.motion.z);
        if (moving > 0.015) {
            // Only moving words receive a short, restrained trailing exposure.
            float2 offset = float2(0.0004, 0.0013) * moving;
            if (u.motion.y > 0.5) offset.y = -offset.y;
            color = color * 0.76 + artwork.sample(s, source + offset) * 0.16
                    + artwork.sample(s, source + offset * 2.0) * 0.08;
        }
        return color * u.animation.w;
    }
    """#
}
