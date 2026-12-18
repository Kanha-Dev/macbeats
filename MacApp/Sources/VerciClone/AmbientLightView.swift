import AppKit
import Metal
import MetalKit
import simd

/// Raw values remain decodable for legacy settings; each family now has one look.
enum LightMotionVersion: Int, CaseIterable, Codable, Sendable {
    case one = 1, two, three, four

    func title(for mode: AmbientAnimationMode) -> String {
        switch mode {
        case .wavePerimeter:return "Surge"
        case .cometTrail:return "Meteor Rush"
        case .plasmaStorm:return "Arc"
        case .emberWake:return "Flare"
        default:return "Default"
        }
    }
    func detail(for mode: AmbientAnimationMode) -> String {
        switch mode {
        case .wavePerimeter:return "A broad water ribbon with soft rolling packets"
        case .cometTrail:return "Two fast meteors with weaving luminous trails"
        case .plasmaStorm:return "A bright electric arc with a fine charged filament"
        case .emberWake:return "Curling tongues and gently rising sparks"
        default:return ""
        }
    }

    fileprivate var shaderIndex: Float { Float(rawValue - 1) }

    /// A positive periodic velocity creates soft dwell/surge packets without
    /// changing the existing integrated clock or reversing the moving head.
    var waveSurgeCoefficients: (a: Double, b: Double, n: Double, m: Double, offset: Double) { (0.55,0.10,2,5,0.8) }
    func waveFlowPhase(_ phase: Double) -> Double {
        let c=waveSurgeCoefficients,tau=Double.pi*2
        return phase-c.a*sin(tau*c.n*phase)/(tau*c.n)-c.b*(sin(tau*c.m*phase+c.offset)-sin(c.offset))/(tau*c.m)
    }
    func waveFlowRate(_ phase: Double) -> Double {
        let c=waveSurgeCoefficients,tau=Double.pi*2
        return 1-c.a*cos(tau*c.n*phase)-c.b*cos(tau*c.m*phase+c.offset)
    }

}

enum AmbientAnimationMode: String, CaseIterable, Codable, Sendable {
    case standard = "Default"
    case musicSync = "Music Sync"
    case idle = "Idle"
    case still = "No Animation"
    case perimeter = "Perimeter Orbit"
    case wavePerimeter = "Wave Perimeter"
    case cometTrail = "Comet Trail"
    case plasmaStorm = "Plasma Storm"
    case emberWake = "Ember Wake"

    /// Legacy cases remain decodable for old settings and the internal
    /// no-audio fallback; only the current styles appear in pickers/cycling.
    static var allCases: [Self] { [.perimeter, .wavePerimeter, .cometTrail, .plasmaStorm, .emberWake, .musicSync, .standard] }
    var selectable: Self { self == .idle || self == .still ? .perimeter : self }
    var hasVersions: Bool { false }
    var fixedVersion: LightMotionVersion? {
        switch self { case .wavePerimeter,.plasmaStorm:return .one;case .cometTrail,.emberWake:return .two;default:return nil }
    }
    var availableVersions: [LightMotionVersion] { fixedVersion.map{[$0]} ?? [.four] }
    var reactsToAudio: Bool { self == .musicSync || self == .perimeter || hasVersions || fixedVersion != nil }

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .perimeter
    }

    fileprivate var shaderIndex: Float {
        switch self { case .standard: return 0; case .musicSync: return 1; case .idle: return 2; case .still: return 3; case .perimeter: return 4; case .wavePerimeter: return 5; case .plasmaStorm: return 6; case .cometTrail: return 7; case .emberWake: return 8 }
    }
}

struct AmbientRenderState {
    var primary: NSColor
    var secondary: NSColor
    var intensity: Double
    var bass: Double
    var treble: Double
    var beat: Double
    var time: Double
    var thickness: Double
    var glow: Double
    var mode: AmbientAnimationMode
    var notchWidth: Double
    var notchDepth: Double
    var playing: Bool
    var twoColors: Bool
    var animationIntensity: Double
    var version: LightMotionVersion

    init(primary: NSColor, secondary: NSColor, intensity: Double = 0.35,
         bass: Double = 0, treble: Double = 0, beat: Double = 0, time: Double = 0,
         thickness: Double = 0.35, glow: Double = 0.55, mode: AmbientAnimationMode = .musicSync,
         notchWidth: Double = 0, notchDepth: Double = 0, playing: Bool = true, twoColors: Bool = true,
         animationIntensity: Double = 1, version: LightMotionVersion = .four) {
        self.primary = primary; self.secondary = secondary
        self.intensity = intensity; self.bass = bass; self.treble = treble; self.beat = beat
        self.time = time; self.thickness = thickness; self.glow = glow; self.mode = mode
        self.notchWidth = notchWidth; self.notchDepth = notchDepth
        self.playing = playing; self.twoColors = twoColors
        self.animationIntensity = animationIntensity
        self.version = version
    }
}

/// A transparent, display-sized light. It paints only the rim, allowing the
/// existing lyric renderer and the wallpaper to remain visible beneath it.
@MainActor
final class AmbientLightView: NSView {
    private let canvas: AmbientMetalCanvas
    private var enabled = true
    private var active = false
    private var fallbackState: AmbientRenderState?

    var rendererAvailable: Bool { canvas.rendererAvailable }
    var qualityDiagnostics: [String: Any] { canvas.qualityDiagnostics }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame frameRect: NSRect) {
        canvas = AmbientMetalCanvas(frame: NSRect(origin: .zero, size: frameRect.size))
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        canvas = AmbientMetalCanvas(frame: .zero)
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        canvas.autoresizingMask = [.width, .height]
        addSubview(canvas)
        canvas.isPaused = true
    }

    override func layout() {
        super.layout()
        canvas.frame = bounds
    }

    func update(_ state: AmbientRenderState) {
        canvas.update(state)
        if !rendererAvailable { fallbackState = state; needsDisplay = true }
    }

    /// Lock-space windows can report 1x even on a Retina screen.
    func setRenderingScreen(_ screen: NSScreen) { canvas.setRenderingScreen(screen) }
    func setDisplayScale(_ scale: CGFloat) { canvas.setDisplayScale(scale) }
    /// Draw a full logical scene into a small preview's existing pixel buffer.
    /// Nil uses the view's ordinary runtime coordinate system.
    func setLogicalRenderSize(_ size: CGSize?) { canvas.setLogicalRenderSize(size) }

    func setRenderingEnabled(_ enabled: Bool) {
        self.enabled = enabled
        setActive(enabled && !isHiddenOrHasHiddenAncestor)
    }

    private func setActive(_ value: Bool) {
        guard active != value else { return }
        active = value
        canvas.setRenderingEnabled(value)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged),
                                                   name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        setActive(enabled && !isHiddenOrHasHiddenAncestor && window?.isVisible == true)
    }

    override func viewDidHide() { super.viewDidHide(); setActive(false) }
    override func viewDidUnhide() { super.viewDidUnhide(); setActive(enabled && window?.isVisible == true) }
    @objc private func visibilityChanged(_ notification: Notification) {
        setActive(enabled && !isHiddenOrHasHiddenAncestor && window?.isVisible == true)
    }

    /// Reuses the actual GPU pipeline; useful for repeatable visual checks.
    func renderSnapshot(width: Int = 1600, height: Int = 900, background: NSColor = .clear) -> CGImage? {
        canvas.renderSnapshot(width: width, height: height, background: background)
    }

    func renderDisplaySnapshot(background: NSColor = .clear) -> CGImage? {
        canvas.renderSnapshot(width: Int(canvas.drawableSize.width), height: Int(canvas.drawableSize.height),
                              background: background, logicalSize: canvas.logicalRenderSize)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !rendererAvailable, let state = fallbackState else { return }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 13, yRadius: 13)
        path.lineWidth = 2 + CGFloat(max(0, min(1, state.thickness))) * 7
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = state.primary.withAlphaComponent(0.8)
        shadow.shadowBlurRadius = 8 + CGFloat(max(0, min(1, state.glow))) * 55
        shadow.set()
        state.primary.withAlphaComponent(0.9).setStroke()
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}

@MainActor
private final class AmbientMetalCanvas: MTKView, MTKViewDelegate {
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var uniforms = RimUniforms()
    private var lastUpdate = ProcessInfo.processInfo.systemUptime
    private var renderingEnabled = false
    private var needsFrame = true
    private var displayedLevels = SIMD4<Float>(repeating: 0)
    private var displayedPrimary = SIMD4<Float>(0.95, 0.08, 0.29, 1)
    private var displayedSecondary = SIMD4<Float>(0.02, 0.25, 1, 1)
    private var lastDraw = ProcessInfo.processInfo.systemUptime
    private var orbitPhase: Float = 0
    private var hasPhase = false
    private var lastSnapshotGPUMs = 0.0
    private var mode = AmbientAnimationMode.musicSync
    private var version = LightMotionVersion.four
    private var displayScaleOverride: CGFloat?
    private var logicalRenderSizeOverride: CGSize?

    var logicalRenderSize: CGSize { logicalRenderSizeOverride ?? bounds.size }

    var rendererAvailable: Bool { pipeline != nil }
    var qualityDiagnostics: [String: Any] {
        ["backingScale": Double(displayScale), "logicalWidth": Double(bounds.width), "logicalHeight": Double(bounds.height),
         "effectiveRenderWidth":Double(logicalRenderSize.width),"effectiveRenderHeight":Double(logicalRenderSize.height),
         "logicalPointFootprint":Double(logicalRenderSize.width/max(1,drawableSize.width)),
         "drawableWidth": Int(drawableSize.width), "drawableHeight": Int(drawableSize.height),
         "mode": mode.rawValue, "version":version.rawValue,"versionTitle":version.title(for:mode),"versionUniform":Double(uniforms.motion.w),"basePhaseSpeed":Double(phaseSpeed),"snapshotLinearPhase":Double(uniforms.motion.y),"snapshotHeadPhase":mode == .wavePerimeter ? version.waveFlowPhase(Double(uniforms.motion.y)):Double(uniforms.motion.y),"integratedHeadPhase":mode == .wavePerimeter ? version.waveFlowPhase(Double(orbitPhase)):Double(orbitPhase), "renderingEnabled": renderingEnabled, "animationClockRunning": !isPaused,
         "requestedFramesPerSecond": preferredFramesPerSecond,"lastSnapshotGPUMs":lastSnapshotGPUMs]
    }
    private var displayScale: CGFloat { displayScaleOverride ?? Self.validScale(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1) }
    private static func validScale(_ value: CGFloat) -> CGFloat { value.isFinite ? min(4, max(1, value)) : 1 }

    func setDisplayScale(_ scale: CGFloat) {
        displayScaleOverride = Self.validScale(scale)
        updateDrawableSize()
    }

    func setLogicalRenderSize(_ size: CGSize?) {
        let valid = size.flatMap { value -> CGSize? in
            guard value.width.isFinite, value.height.isFinite,
                  value.width >= 1, value.height >= 1,
                  value.width <= 65_536, value.height <= 65_536 else { return nil }
            return value
        }
        guard logicalRenderSizeOverride != valid else { return }
        logicalRenderSizeOverride = valid
        needsFrame = true
        updateScheduling()
    }

    private func updateDrawableSize() {
        layer?.contentsScale = displayScale
        let width = max(1, bounds.width * displayScale), height = max(1, bounds.height * displayScale)
        let limit = min(1, min(8192 / max(width, height), sqrt(24_000_000 / (width * height))))
        let pixels = CGSize(width: max(1, (width * limit).rounded(.down)), height: max(1, (height * limit).rounded(.down)))
        if drawableSize != pixels { drawableSize = pixels; needsFrame = true }
    }

    override func layout() { super.layout(); updateDrawableSize() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); updateDrawableSize() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); updateDrawableSize(); updateDisplayRefreshRate() }

    init(frame: NSRect) {
        super.init(frame: frame, device: MTLCreateSystemDefaultDevice())
        configure()
    }
    required init(coder: NSCoder) { super.init(coder: coder); configure() }

    private func configure() {
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        autoResizeDrawable = false
        updateDisplayRefreshRate()
        NotificationCenter.default.addObserver(self, selector: #selector(displayRateChanged), name: NSWindow.didChangeScreenNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(displayRateChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        enableSetNeedsDisplay = false
        isPaused = true
        updateDrawableSize()
        guard let device else { return }
        queue = device.makeCommandQueue()
        do {
            let library = try device.makeLibrary(source: Self.shader, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "ambientVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "ambientRim")
            descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
            let color = descriptor.colorAttachments[0]!
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.sourceAlphaBlendFactor = .one
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            delegate = self
        } catch {
            NSLog("Lumn ambient Metal: %@", error.localizedDescription)
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func displayRateChanged(_ note: Notification) {
        if note.name == NSApplication.didChangeScreenParametersNotification || (note.object as? NSWindow) === window { updateDisplayRefreshRate() }
    }
    private weak var renderingScreen: NSScreen?
    func setRenderingScreen(_ screen: NSScreen) { renderingScreen = screen; updateDisplayRefreshRate() }
    private func updateDisplayRefreshRate() {
        preferredFramesPerSecond = BeatsRefreshRatePolicy.framesPerSecond(hardwareMaximum: renderingScreen?.maximumFramesPerSecond ?? BeatsRefreshRatePolicy.hardwareMaximum(for: self))
    }
    private var phaseSpeed: Float {
        switch mode {
        case .perimeter,.standard: return 0.075
        case .musicSync: return 0.060
        case .wavePerimeter: return 0.14
        case .cometTrail: return 0.19
        case .plasmaStorm: return 0.12
        case .emberWake: return 0.14
        case .idle,.still: return 0.030
        }
    }

    func update(_ state: AmbientRenderState) {
        let previous = uniforms
        let nextVersion = state.mode.fixedVersion ?? state.version
        mode = state.mode
        version = nextVersion
        func unit(_ value: Double) -> Float { value.isFinite ? Float(min(1, max(0, value))) : 0 }
        func rgba(_ color: NSColor) -> SIMD4<Float> {
            let rgb = color.usingColorSpace(.sRGB) ?? .white
            return SIMD4(Float(rgb.redComponent), Float(rgb.greenComponent), Float(rgb.blueComponent), Float(rgb.alphaComponent))
        }
        uniforms.primary = rgba(state.primary)
        uniforms.secondary = rgba(state.secondary)
        uniforms.geometry.z = Float(max(0, state.notchWidth))
        uniforms.geometry.w = Float(max(0, state.notchDepth))
        let motionAmount = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : unit(state.animationIntensity)
        let clockTime = (state.mode.reactsToAudio && !state.playing) || motionAmount == 0 ? uniforms.clock.x
            : (state.time.isFinite ? Float(state.time.truncatingRemainder(dividingBy: 10000)) : 0)
        uniforms.clock = SIMD4(clockTime,
                               state.mode.shaderIndex, state.playing ? 1 : 0, state.twoColors ? 1 : 0)
        uniforms.levels = SIMD4(unit(state.intensity), unit(state.bass), unit(state.treble), unit(state.beat))
        uniforms.appearance = SIMD4(unit(state.thickness), unit(state.glow), 0, 13)
        uniforms.motion.x = motionAmount
        uniforms.motion.w = version.shaderIndex
        // The explicit timestamp makes snapshots repeatable. On-screen orbit
        // position is integrated separately so changing energy cannot jump it.
        if state.mode.fixedVersion != nil {
            if motionAmount == 0 { uniforms.motion.y = 0 }
            else if state.playing {
                let absoluteTime = state.time.isFinite ? state.time : 0
                uniforms.motion.y = Float((absoluteTime * Double(phaseSpeed) * Double(motionAmount)).truncatingRemainder(dividingBy: 1))
            }
        } else {
            uniforms.motion.y = uniforms.motion.x > 0 ? (clockTime * phaseSpeed).truncatingRemainder(dividingBy: 1) : 0
        }
        if !hasPhase { orbitPhase = uniforms.motion.y; hasPhase = true }
        if state.mode == .still { uniforms.clock.x = 0; uniforms.levels = .zero }
        if motionAmount == 0 { uniforms.levels = .zero }
        if state.mode.reactsToAudio && !state.playing { uniforms.levels = .zero }
        lastUpdate = ProcessInfo.processInfo.systemUptime
        if uniforms != previous { needsFrame = true }
        updateScheduling()
    }

    func setRenderingEnabled(_ enabled: Bool) {
        if renderingEnabled != enabled { needsFrame = true }
        if enabled && !renderingEnabled { lastDraw = ProcessInfo.processInfo.systemUptime }
        renderingEnabled = enabled
        updateScheduling()
    }

    private var animates: Bool {
        uniforms.motion.x > 0 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && mode != .still && !(mode.reactsToAudio && uniforms.clock.z < 0.5)
    }

    private func updateScheduling() {
        isPaused = !renderingEnabled || !rendererAvailable || !animates
        if renderingEnabled && !animates && needsFrame && window?.isVisible == true { draw() }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsFrame = true }
    func draw(in view: MTKView) {
        guard let pipeline, let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let command = queue?.makeCommandBuffer() else { return }
        var frame = uniforms
        let now = ProcessInfo.processInfo.systemUptime
        let dt = Float(min(0.05, max(0.001, now - lastDraw))); lastDraw = now
        let response = animates ? 1 - exp(-dt * 9) : 1
        displayedLevels += (uniforms.levels - displayedLevels) * response
        displayedPrimary += (uniforms.primary - displayedPrimary) * response
        displayedSecondary += (uniforms.secondary - displayedSecondary) * response
        frame.levels = displayedLevels; frame.primary = displayedPrimary; frame.secondary = displayedSecondary
        if animates {
            let audioSpeed = mode.reactsToAudio ? displayedLevels.x * 0.025 + displayedLevels.w * 0.045 : 0
            orbitPhase = (orbitPhase + dt * (phaseSpeed + audioSpeed) * frame.motion.x).truncatingRemainder(dividingBy: 1)
        }
        frame.motion.y = orbitPhase
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { frame.motion.x = 0 }
        frame.geometry.x = Float(max(1, logicalRenderSize.width))
        frame.geometry.y = Float(max(1, logicalRenderSize.height))
        frame.motion.z = Float(max(1, logicalRenderSize.width) / max(1, drawableSize.width))
        if animates { frame.clock.x += Float(ProcessInfo.processInfo.systemUptime - lastUpdate) }
        encode(command: command, pass: pass, pipeline: pipeline, uniforms: &frame)
        command.present(drawable)
        command.commit()
        needsFrame = false
    }

    private func encode(command: MTLCommandBuffer, pass: MTLRenderPassDescriptor,
                        pipeline: MTLRenderPipelineState, uniforms: inout RimUniforms) {
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<RimUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    func renderSnapshot(width: Int, height: Int, background: NSColor, logicalSize: CGSize? = nil) -> CGImage? {
        guard width > 0, height > 0, let device, let pipeline, let command = queue?.makeCommandBuffer() else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: colorPixelFormat, width: width, height: height, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = [.renderTarget, .shaderRead]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        let bg = background.usingColorSpace(.sRGB) ?? .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(bg.redComponent, bg.greenComponent, bg.blueComponent, bg.alphaComponent)
        var snapshot = uniforms
        snapshot.geometry.x = Float(logicalSize?.width ?? logicalRenderSizeOverride?.width ?? CGFloat(width))
        snapshot.geometry.y = Float(logicalSize?.height ?? logicalRenderSizeOverride?.height ?? CGFloat(height))
        snapshot.motion.z = snapshot.geometry.x / Float(width)
        encode(command: command, pass: pass, pipeline: pipeline, uniforms: &snapshot)
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { return nil }
        lastSnapshotGPUMs=max(0,command.gpuEndTime-command.gpuStartTime)*1000
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private struct RimUniforms: Equatable {
        var geometry = SIMD4<Float>(1600, 900, 0, 0)
        var clock = SIMD4<Float>(0, 1, 1, 1)
        var levels = SIMD4<Float>(0.35, 0, 0, 0)
        var appearance = SIMD4<Float>(0.35, 0.55, 0, 13)
        var primary = SIMD4<Float>(0.95, 0.08, 0.29, 1)
        var secondary = SIMD4<Float>(0.02, 0.25, 1, 1)
        var motion = SIMD4<Float>(1, 0, 0, 0)
    }

    // An independently written analytic light field, not an extracted shader.
    private static let shader = #"""
    #include <metal_stdlib>
    using namespace metal;
    struct Raster { float4 position [[position]]; float2 uv; };
    struct Uniforms { float4 geometry, clock, levels, appearance, primary, secondary, motion; };
    vertex Raster ambientVertex(uint id [[vertex_id]]) {
        float2 p[3] = { float2(-1,-1), float2(3,-1), float2(-1,3) };
        Raster r; r.position = float4(p[id],0,1); r.uv = (p[id]+1)*0.5; return r;
    }
    float roundBox(float2 p, float2 halfSize, float radius) {
        float2 q = abs(p) - halfSize + radius;
        return length(max(q,0.0)) + min(max(q.x,q.y),0.0) - radius;
    }
    void lineHit(float2 p, float2 a, float2 b, float start, thread float2 &hit) {
        float2 ab = b-a;
        float segmentLength = length(ab);
        float t = segmentLength > 0.001 ? clamp(dot(p-a,ab)/dot(ab,ab),0.0,1.0) : 0;
        float2 delta = p-(a+ab*t);
        float distanceSquared = dot(delta,delta);
        if (distanceSquared < hit.x) hit = float2(distanceSquared,start+segmentLength*t);
    }
    void arcHit(float2 p, float2 center, float radius, float startAngle, float direction,
                float start, thread float2 &hit) {
        const float pi = 3.14159265359;
        float2 delta = p-center;
        float angle = atan2(delta.y,delta.x)-startAngle;
        if (angle > pi) angle -= 2*pi;
        if (angle < -pi) angle += 2*pi;
        angle *= direction;
        float2 a = center+radius*float2(cos(startAngle),sin(startAngle));
        float2 b = center+radius*float2(cos(startAngle+direction*pi*0.5),sin(startAngle+direction*pi*0.5));
        float2 point;
        float along;
        if (angle >= 0 && angle <= pi*0.5 && dot(delta,delta) > 0.0001) {
            point = center+radius*normalize(delta); along = angle*radius;
        } else if (dot(p-a,p-a) < dot(p-b,p-b)) {
            point = a; along = 0;
        } else { point = b; along = pi*0.5*radius; }
        float d = dot(p-point,p-point);
        if (d < hit.x) hit = float2(d,start+along);
    }
    // Clockwise true arc length of the rounded outer contour, beginning at
    // the top-left tangent. Corner motion has the same speed as straight edges.
    float2 outerContour(float2 p, float2 size, float radius) {
        const float halfPi = 1.57079632679;
        float left = 0.65, top = 0.65, right = size.x-0.65, bottom = size.y-0.65;
        float w = max(0.001,right-left-2*radius), h = max(0.001,bottom-top-2*radius), c = halfPi*radius;
        float along;
        if (p.x > right-radius && p.y < top+radius) {
            float2 v = p-float2(right-radius,top+radius);
            along = w+atan2(max(0.0,v.x),max(0.0,-v.y))*radius;
        } else if (p.x > right-radius && p.y > bottom-radius) {
            float2 v = p-float2(right-radius,bottom-radius);
            along = w+c+h+atan2(max(0.0,v.y),max(0.0,v.x))*radius;
        } else if (p.x < left+radius && p.y > bottom-radius) {
            float2 v = p-float2(left+radius,bottom-radius);
            along = 2*w+2*c+h+atan2(max(0.0,-v.x),max(0.0,v.y))*radius;
        } else if (p.x < left+radius && p.y < top+radius) {
            float2 v = p-float2(left+radius,top+radius);
            along = 2*w+3*c+2*h+atan2(max(0.0,-v.y),max(0.0,-v.x))*radius;
        } else {
            float4 d = abs(float4(p.y-top,right-p.x,bottom-p.y,p.x-left));
            float nearest = min(min(d.x,d.y),min(d.z,d.w));
            along = d.x == nearest ? clamp(p.x-left-radius,0.0,w)
                : (d.y == nearest ? w+c+clamp(p.y-top-radius,0.0,h)
                : (d.z == nearest ? w+2*c+h+clamp(right-radius-p.x,0.0,w)
                : 2*w+3*c+h+clamp(bottom-radius-p.y,0.0,h)));
        }
        float sd = roundBox(p-size*0.5,size*0.5-float2(0.65),radius);
        return float2(sd*sd,along);
    }
    // Returns positive inward distance, normalized path position, and coverage.
    // The notch is part of the same path, including all four rounded joins.
    float3 perimeterContour(float2 p, float2 size, float radius, float notchWidth, float notchDepth, float pixel) {
        const float pi = 3.14159265359;
        float w = size.x-1.3-2*radius, h = size.y-1.3-2*radius;
        float length = 2*w+2*h+2*pi*radius;
        float outerSD = roundBox(p-size*0.5,size*0.5-float2(0.65),radius);
        float2 hit = outerContour(p,size,radius);
        bool inside = outerSD <= 0;
        if (notchWidth > 2 && notchDepth > 3) {
            float top = 0.65, depth = min(notchDepth,size.y*0.2);
            float halfWidth = min(notchWidth,size.x*0.45)*0.5;
            float nl = size.x*0.5-halfWidth, nr = size.x*0.5+halfWidth;
            float entry = min(10.0,(depth-top)*0.25), lower = min(11.0,min(halfWidth*0.5,(depth-top)*0.3));
            float vertical = max(0.0,depth-top-entry-lower), floorWidth = max(0.0,2*halfWidth-2*lower);
            float start = nl-entry-0.65-radius;
            float span = pi*(entry+lower)+2*vertical+floorWidth;
            float removed = 2*halfWidth+2*entry, added = span-removed;
            if (hit.y > start+removed) hit.y += added;
            else if (hit.y >= start && hit.y <= start+removed) hit.x = 1e20;
            length += added;
            float2 boxDelta = max(max(float2(nl-entry,top)-p,p-float2(nr+entry,depth)),float2(0));
            if (dot(boxDelta,boxDelta) <= hit.x) {
                lineHit(p,float2(0.65+radius,top),float2(nl-entry,top),0,hit);
                float cursor = start;
                arcHit(p,float2(nl-entry,top+entry),entry,-pi*0.5,1,cursor,hit); cursor += pi*0.5*entry;
                lineHit(p,float2(nl,top+entry),float2(nl,depth-lower),cursor,hit); cursor += vertical;
                arcHit(p,float2(nl+lower,depth-lower),lower,pi,-1,cursor,hit); cursor += pi*0.5*lower;
                lineHit(p,float2(nl+lower,depth),float2(nr-lower,depth),cursor,hit); cursor += floorWidth;
                arcHit(p,float2(nr-lower,depth-lower),lower,pi*0.5,-1,cursor,hit); cursor += pi*0.5*lower;
                lineHit(p,float2(nr,depth-lower),float2(nr,top+entry),cursor,hit); cursor += vertical;
                arcHit(p,float2(nr+entry,top+entry),entry,pi,1,cursor,hit); cursor += pi*0.5*entry;
                lineHit(p,float2(nr+entry,top),float2(size.x-0.65-radius,top),cursor,hit);
            }
            bool notchInside = false;
            if (p.y <= top+entry) {
                float dx = sqrt(max(0.0,entry*entry-pow(p.y-(top+entry),2.0)));
                notchInside = p.x >= nl-entry+dx && p.x <= nr+entry-dx;
            } else if (p.y <= depth-lower) notchInside = p.x >= nl && p.x <= nr;
            else if (p.y <= depth) {
                float2 q = float2(max(0.0,abs(p.x-size.x*0.5)-(halfWidth-lower)),p.y-(depth-lower));
                notchInside = dot(q,q) <= lower*lower;
            }
            inside = inside && !notchInside;
        }
        float distance = sqrt(max(0.0,hit.x));
        float sd = inside ? -distance : distance;
        float coverage = 1-smoothstep(-pixel*0.7,pixel*0.7,sd);
        return float3(distance,fract(hit.y/max(1.0,length)),coverage);
    }
    // Deep filled ribbons cross the medial axes of nearest contour pieces.
    // Blend all nearby projected phases there, while retaining exact geometric
    // distance/coverage. Wrapped local deltas keep the0/1 join continuous.
    void wavePhaseLine(float2 p, float2 a, float2 b, float start, float total,
                       float referenceDistance, float referencePhase, float softness,
                       thread float2 &sum) {
        float2 ab=b-a;
        float lengthSquared=dot(ab,ab);
        float t=lengthSquared>0.001 ? clamp(dot(p-a,ab)/lengthSquared,0.0,1.0):0;
        float distance=length(p-(a+ab*t));
        float q=max(0.0,distance-referenceDistance)/softness;
        if (q>4.5) return;
        float weight=exp(-q*q);
        float phase=(start+sqrt(lengthSquared)*t)/total;
        float delta=fract(phase-referencePhase+0.5)-0.5;
        sum+=float2(delta*weight,weight);
    }
    float waveContourPhase(float2 p, float2 size, float radius, float notchWidth,
                           float notchDepth, float distance, float referencePhase) {
        const float pi=3.14159265359;
        float left=0.65,top=0.65,right=size.x-0.65,bottom=size.y-0.65;
        float w=max(0.001,right-left-2*radius),h=max(0.001,bottom-top-2*radius),c=pi*0.5*radius;
        float added=0,total=2*w+2*h+4*c;
        float softness=6+min(175.0,distance)*0.38;
        float2 sum=float2(0);
        if (notchWidth>2 && notchDepth>3) {
            float depth=min(notchDepth,size.y*0.2),halfWidth=min(notchWidth,size.x*0.45)*0.5;
            float nl=size.x*0.5-halfWidth,nr=size.x*0.5+halfWidth;
            float entry=min(10.0,(depth-top)*0.25),lower=min(11.0,min(halfWidth*0.5,(depth-top)*0.3));
            float vertical=max(0.0,depth-top-entry-lower),floorWidth=max(0.0,2*halfWidth-2*lower);
            float start=nl-entry-left-radius,span=pi*(entry+lower)+2*vertical+floorWidth;
            added=span-(2*halfWidth+2*entry);total+=added;
            wavePhaseLine(p,float2(left+radius,top),float2(nl-entry,top),0,total,distance,referencePhase,softness,sum);
            float cursor=start+pi*0.5*entry;
            wavePhaseLine(p,float2(nl,top+entry),float2(nl,depth-lower),cursor,total,distance,referencePhase,softness,sum);cursor+=vertical+pi*0.5*lower;
            wavePhaseLine(p,float2(nl+lower,depth),float2(nr-lower,depth),cursor,total,distance,referencePhase,softness,sum);cursor+=floorWidth+pi*0.5*lower;
            wavePhaseLine(p,float2(nr,depth-lower),float2(nr,top+entry),cursor,total,distance,referencePhase,softness,sum);cursor+=vertical+pi*0.5*entry;
            wavePhaseLine(p,float2(nr+entry,top),float2(right-radius,top),cursor,total,distance,referencePhase,softness,sum);
        } else {
            wavePhaseLine(p,float2(left+radius,top),float2(right-radius,top),0,total,distance,referencePhase,softness,sum);
        }
        wavePhaseLine(p,float2(right,top+radius),float2(right,bottom-radius),w+added+c,total,distance,referencePhase,softness,sum);
        wavePhaseLine(p,float2(right-radius,bottom),float2(left+radius,bottom),w+added+2*c+h,total,distance,referencePhase,softness,sum);
        wavePhaseLine(p,float2(left,bottom-radius),float2(left,top+radius),2*w+added+3*c+h,total,distance,referencePhase,softness,sum);
        return sum.y>0.00000001 ? fract(referencePhase+sum.x/sum.y+1.0):referencePhase;
    }
    fragment float4 ambientRim(Raster in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 size = max(u.geometry.xy, float2(1));
        float2 p = float2(in.uv.x,1-in.uv.y) * size;
        float mode = u.clock.y;
        // A thick inward ribbon needs enough bend radius to retain a round
        // inner corner rather than pinching to a sharp miter.
        float corner = min(mode > 4.5 ? max(30.0,u.appearance.w) : u.appearance.w, min(size.x,size.y)*0.04);
        float playing = u.clock.z;
        float energy = clamp(u.levels.x*0.55+u.levels.y*0.30+u.levels.w*0.40,0.0,1.3);
        if (mode > 3.5) {
            // The entire interior is transparent beyond the halo. Reject it
            // before the more detailed rounded/notched path calculations.
            float innerDistance = -roundBox(p-size*0.5,size*0.5-float2(0.65),corner);
            if (innerDistance > 280+max(0.0,u.geometry.w)) return float4(0);
            float3 path = perimeterContour(p,size,corner,u.geometry.z,u.geometry.w,max(0.125,u.motion.z));
            if (path.z < 0.001) return float4(0);
            float d = path.x, along = path.y;
            float reaction = energy*playing;
            if (mode > 4.5) {
                // Fixed fields use a continuous clock and coherent spatial
                // interference. Nothing is re-randomized on a display frame.
                const float tau = 6.28318530718;
                float v = mode < 6.5 ? 0.0:1.0, richness = v/3.0;
                float motion = u.motion.x, t = u.clock.x;
                float phase = u.motion.y, glow = u.appearance.y;
                if (mode < 5.5) {
                    float a=0.55,b=0.10,n=2.0,m=5.0,offset=0.8;
                    phase=fract(phase-a*sin(tau*n*phase)/(tau*n)-b*(sin(tau*m*phase+offset)-sin(offset))/(tau*m));
                }
                float confine = 1-smoothstep(min(120.0,min(size.x,size.y)*0.17),min(175.0,min(size.x,size.y)*0.26),d);
                if (confine < 0.001) return float4(0);
                if (mode<5.5) along=waveContourPhase(p,size,corner,u.geometry.z,u.geometry.w,d,along);
                float perimeter = 2*(size.x+size.y);
                float behind = fract(phase-along+1.0), separation = abs(along-phase);
                float head = exp(-pow(min(separation,1-separation)/(0.014+v*0.004),2.0));
                float tailLength = 0.09+v*0.018;
                float tail = exp(-behind/tailLength)*smoothstep(0.0,0.004,behind)*(1-smoothstep(0.32+v*0.025,0.43+v*0.025,behind));
                float activity = max(head,tail*0.94);
                float colorFlow = 0.5+0.5*sin((along-phase)*tau+0.5);
                float3 tint = u.clock.w > 0.5 ? mix(u.secondary.rgb,u.primary.rgb,colorFlow) : u.primary.rgb;
                float alpha = 0, coreTint = 0;
                float quiet = exp(-d/1.25)*0.0065;
                if (mode < 6.5 && activity < 0.002) {
                    alpha = quiet*path.z;
                    return alpha < 0.001 ? float4(0) : float4(tint*alpha,alpha);
                }
                // Decimal clock frequencies complete integer cycles in the
                // existing10000-second clock period, without a short orbit loop.
                float slow = tau*fract(t*0.3713), churn = tau*fract(t*0.6181), rush = tau*fract(t*1.1279);
                if (mode < 5.5) {
                    // Surge: a filled water body with broad rolling packets
                    // and a soft moving reflection, without fine wire layers.
                    float waves = max(7.0,round(perimeter/520));
                    float fluidPhase = along*tau*waves;
                    float packet = 0.5+0.5*sin(fluidPhase-slow+0.7*sin(along*tau*3+churn));
                    float depth = 13+u.appearance.x*40+reaction*15;
                    float height = 2.5+depth*(0.58+packet*0.42)*(0.50+activity*0.50);
                    // Interior contour coordinates meet at a medial axis near
                    // corners. Smooth the volume there to avoid diagonal cuts.
                    float cornerMix = 1-smoothstep(75.0,150.0,length(min(p,size-p)));
                    height = mix(height,2.5+depth*0.79*(0.50+activity*0.50),cornerMix);
                    float softness = 4+u.appearance.x*7;
                    float2 innerHalf = max(float2(1),size*0.5-float2(height));
                    float innerRadius = min(max(18.0,softness*2),min(innerHalf.x,innerHalf.y)*0.5);
                    float roundedInner = roundBox(p-size*0.5,innerHalf,innerRadius);
                    // Only the inner water surface is rounded. The physical
                    // screen/notch contour and its coverage remain unchanged.
                    float innerSurface = mix(height-d,roundedInner,cornerMix);
                    float waterDepth = height-innerSurface;
                    float body = smoothstep(-softness,softness,innerSurface);
                    float normalizedDepth = clamp(waterDepth/max(1.0,height),0.0,1.0);
                    float volume = 0.62+0.38*pow(1-normalizedDepth,0.65);
                    float sheenCenter = height*(0.32+0.16*sin(fluidPhase+slow));
                    float sheen = exp(-pow((waterDepth-sheenCenter)/max(8.0,height*0.27),2.0))*(0.45+0.55*(0.5+0.5*sin(along*tau*(waves+3)+slow)));
                    float cornerSheen = exp(-pow((waterDepth-height*0.36)/max(8.0,height*0.29),2.0))*(0.65+0.35*sin(slow+churn));
                    sheen = mix(sheen,cornerSheen,cornerMix);
                    float bodyFlow = 0.82+0.13*sin(fluidPhase*2+waterDepth*0.035-churn+sin(along*tau*5+slow)*0.6)*(1-cornerMix*0.8)+sheen*0.13;


                    float surface = exp(-pow((innerSurface-softness*0.8)/(softness*0.95),2.0));
                    alpha = quiet+(body*volume*bodyFlow+surface*0.14)*activity*(0.98+reaction*0.16);
                    alpha += exp(-d/(11+glow*20))*glow*activity*0.025;
                    coreTint = body*activity*(0.035+sheen*0.22+surface*head*0.07);
                } else if (mode < 6.5) {
                    // Arc is the sole retained Plasma recipe.
                    float p = along*tau*round(perimeter/175);
                    float jag = sin(p*3-rush*2)+0.46*sin(p*7+churn*3)+0.22*sin(p*13-rush);
                    float ridge = 4+(4+v*3+reaction*7)*activity*(0.5+0.28*jag);
                    float width = 1.2+u.appearance.x*(2+v*0.7)+reaction*0.8;
                    float main = exp(-pow((d-ridge)/width,2.0));
                    float charge = exp(-pow((d-ridge)/(width*(2.8+v*0.6)),2.0))*0.28;
                    alpha = quiet+(main*(0.82+v*0.09)+charge)*activity*(0.84+reaction*0.3);
                    alpha += exp(-d/(10+glow*15))*glow*activity*0.035;
                    coreTint = main*head*0.15;
                } else if (mode < 7.5) {
                    // Meteor Rush retains its two counter-running meteors.
                    alpha = quiet;
                    for (int i=0;i<2;i++) {
                        float offset = i==0 ? 0.0 : 0.39;
                        float direction = i==1 ? -1.0 : 1.0;
                        float lead = fract(phase*direction+offset+sin(slow+float(i)*1.7)*0.006*float(i));
                        float behindComet = fract((lead-along)*direction+1.0);
                        float split = abs(along-lead);
                        float star = exp(-pow(min(split,1-split)/(0.0045+v*0.0014),2.0));
                        float train = exp(-behindComet/(0.055+v*0.013))*smoothstep(0.0,0.004,behindComet)*(1-smoothstep(0.23+v*0.02,0.34+v*0.02,behindComet));
                        float spread = 2.0+u.appearance.x*(3+v)+reaction*2.5;
                        float bend = 3+sin(along*tau*round(perimeter/180)-churn+float(i))*(1+behindComet*(13+v*4))*motion;
                        float wake = exp(-pow((d-(3+bend))/max(1.0,spread*(1-behindComet)),2.0))*train;
                        float headGlow = exp(-pow((d-4.5)/(spread*1.15),2.0))*star;

                        float weight = i==0 ? 1.0 : 0.52+v*0.07;
                        alpha += (headGlow*(0.94+reaction*0.20)+wake*0.66)*weight;
                        alpha += exp(-d/(7+glow*15))*glow*(star*0.13+train*0.025)*weight;
                        coreTint = max(coreTint,headGlow*0.27);
                    }
                } else {
                    // Ember tongues rise inward from the rim. Spark lifetimes
                    // fade at both ends, so their wrapping never pops a frame.
                    float p = along*tau*round(perimeter/(190-v*12));
                    float wind = sin(along*tau*3+slow)+0.5*sin(along*tau*7-churn);
                    float shear = d*(0.018+richness*0.025)*wind;
                    float flicker = 0.5+0.5*sin(p-churn+sin(p*2+slow)*0.7+sin(along*tau*5+slow)*0.8+shear);
                    float height = (10+u.appearance.x*(18+v*13)+reaction*(8+v*7))*activity;
                    float tongue = pow(flicker,2.1+v*0.14);
                    float ridge = 2.5+height*(0.16+0.84*tongue);
                    float width = 2.6+u.appearance.x*(5+v*2)+reaction*2;
                    float flame = (1-smoothstep(ridge-width*0.6,ridge+width*0.6,d))*exp(-d/(8+height*0.62))*(0.72+0.28*flicker);
                    float base = exp(-d/(4+height*0.25))*pow(0.35+0.65*flicker,1.5);
                    float wisps = 0, sparks = 0;
                    if (v > 0.5) {
                        float rise = 3+height*(0.35+0.65*(0.5+0.5*sin(p*2+churn+shear)));
                        wisps = exp(-pow((d-rise)/(1+u.appearance.x*1.7),2.0))*pow(0.5+0.5*sin(along*tau*7+slow),2.0);
                    }
                    float life = fract(t*0.3713+along*(73+v*7));
                    float specks = pow(max(0.0,sin(along*tau*(131+v*13)-rush)),26.0);
                    float sparkHeight = 4+(16+v*12)*life;
                    sparks = specks*exp(-pow((d-sparkHeight)/(0.8+u.appearance.x),2.0))*pow(sin(life*3.14159265),2.0);
                    alpha = quiet+(flame*(0.87+v*0.05)+base*0.12+wisps*0.13+sparks*(0.40+v*0.16))*activity*(0.84+reaction*0.25);
                    alpha += exp(-d/(9+glow*18))*glow*activity*0.035;
                    coreTint = flame*head*0.07;
                }
                alpha = clamp(alpha,0.0,1.0)*path.z*confine;
                if (alpha < 0.001) return float4(0);
                tint = mix(tint,u.primary.rgb,head*0.25);
                tint = mix(tint,float3(1),clamp(coreTint,0.0,0.27));
                return float4(tint*alpha,alpha);
            }
            float thickness = (0.85+u.appearance.x*3.0)*(1+reaction*0.13);
            float core = exp(-pow(d/max(0.7,thickness),1.8));
            float spill = exp(-d/(4+u.appearance.y*24))*u.appearance.y*0.32;
            float halo = exp(-d/(14+u.appearance.y*46))*u.appearance.y*0.055;
            if (core+spill+halo < 0.001) return float4(0);
            float phase = u.motion.y;
            float behind = fract(phase-along+1.0);
            float separation = abs(along-phase);
            float head = exp(-pow(min(separation,1-separation)/0.0065,2.0));
            float tail = exp(-behind/0.135)*smoothstep(0.0,0.005,behind)*(1-smoothstep(0.48,0.62,behind));
            float travel = max(head,tail*0.84);
            float exposure = 0.19+travel*(0.91+reaction*0.23);
            float alpha = clamp((core*0.90+spill+halo)*exposure,0.0,1.0)*path.z;
            float blend = 0.5+0.5*sin((along-phase)*6.2831853+0.5);
            float3 tint = u.clock.w > 0.5 ? mix(u.secondary.rgb,u.primary.rgb,blend) : u.primary.rgb;
            tint = mix(tint,u.primary.rgb,head*0.5);
            tint = mix(tint,float3(1),head*0.055);
            return float4(tint*alpha,alpha);
        }
        float sd = roundBox(p-size*0.5, size*0.5-float2(0.65), corner);
        if (u.geometry.z > 0 && u.geometry.w > 0) {
            float2 halfNotch = float2(min(u.geometry.z,size.x*0.45)*0.5, u.geometry.w*0.5+10);
            float notch = roundBox(p-float2(size.x*0.5,u.geometry.w*0.5-10),halfNotch,9.0);
            sd = max(sd,-notch);
        }
        float coverage = 1-smoothstep(-0.6,0.65,sd);
        if (coverage < 0.001) return float4(0);
        float distance = max(0.0,-sd);
        float time = u.clock.x;
        float reaction = mode > 0.5 && mode < 1.5 ? energy*playing : 0.22;
        float speed = mode < 0.5 ? 0.32 : (mode < 1.5 ? 0.19 : (mode < 2.5 ? 0.085 : 0));
        float phase = time*speed*u.motion.x;
        float angle = atan2((p.y-size.y*0.5)/size.y,(p.x-size.x*0.5)/size.x);
        float flow = sin(angle*2.0+phase + 0.24*sin(angle*3-phase*0.6));
        float blend = smoothstep(-0.7,0.8,flow);
        float3 tint = mix(u.secondary.rgb,u.primary.rgb,blend);
        if (u.clock.w < 0.5) tint = u.primary.rgb;
        float thickness = 1.15 + u.appearance.x*7.5;
        thickness *= 1+reaction*0.22;
        float glow = u.appearance.y;
        float ripple = 1 + (mode > 2.5 ? 0 : 0.07*sin(angle*4-phase*2.1)*(0.25+reaction)*u.motion.x);
        float d = distance/ripple;
        float core = exp(-pow(d/max(thickness,0.7),1.8));
        float spill = exp(-d/(6+glow*37))*glow*0.36;
        float halo = exp(-d/(24+glow*84))*glow*0.075;
        float luminance = mode > 0.5 && mode < 1.5 ? (0.58+reaction*0.58) : 0.83;
        float alpha = clamp((core*0.94+spill+halo)*luminance,0.0,1.0)*coverage;
        float whiteCore = core*0.035*(0.5+(mode > 0.5 && mode < 1.5 ? u.levels.z : 0));
        float3 color = min(float3(1),tint+whiteCore);
        return float4(color*alpha,alpha);
    }
    """#
}
