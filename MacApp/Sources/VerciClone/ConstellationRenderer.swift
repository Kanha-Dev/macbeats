import AppKit
import QuartzCore
import CoreText

/// Cached local glyph ink excludes paper, guide artwork and transparent
/// CATextLayer backing padding. Build only when glyph configuration changes.
@MainActor private enum LyricContextInkBounds {
    private static var textInk: [String:CGRect] = [:]
    private static func fontKey(_ value:Any?) -> String {
        if let font=value as? NSFont {let traits=font.fontDescriptor.object(forKey:.traits) as? [NSFontDescriptor.TraitKey:Any];return "\(font.fontName)|\(font.pointSize)|\(font.fontDescriptor.symbolicTraits.rawValue)|\((traits?[.weight] as? NSNumber)?.doubleValue ?? 0)|\((traits?[.width] as? NSNumber)?.doubleValue ?? 0)|\((traits?[.slant] as? NSNumber)?.doubleValue ?? 0)"}
        if let name=value as? String {return name}
        guard let value else{return "default"}
        if CFGetTypeID(value as CFTypeRef)==CTFontGetTypeID() {
            let font=value as! CTFont
            return "\(CTFontCopyPostScriptName(font))|\(CTFontGetSize(font))|\(CTFontGetSymbolicTraits(font).rawValue)"
        }
        if CFGetTypeID(value as CFTypeRef)==CGFont.typeID {return "CG:\(String(describing:(value as! CGFont).postScriptName))"}
        return "unknown-font-type:\(CFGetTypeID(value as CFTypeRef))"
    }
    private static func textKey(_ value:Any?) -> String {
        guard let attributed=value as? NSAttributedString else{return value as? String ?? ""}
        var parts=[attributed.string]
        attributed.enumerateAttributes(in:NSRange(location:0,length:attributed.length)){attributes,range,_ in
            parts.append("\(range)|\(fontKey(attributes[.font]))|\((attributes[.kern] as? NSNumber)?.doubleValue ?? 0)|\((attributes[.baselineOffset] as? NSNumber)?.doubleValue ?? 0)|\((attributes[.ligature] as? NSNumber)?.intValue ?? 1)")
        }
        return parts.joined(separator:"|")
    }
    #if MAC_BEATS_RENDER_FIXTURE
    private static var builds=0,hits=0,totalMs=0.0,maxMs=0.0
    static var metrics:[String:Double] {["builds":Double(builds),"hits":Double(hits),"missTotalMs":totalMs,"missMaximumMs":maxMs]}
    #endif
    static func ink(_ text: CATextLayer) -> CGRect {
        #if MAC_BEATS_RENDER_FIXTURE
        let started=ProcessInfo.processInfo.systemUptime
        #endif
        let key = "\(textKey(text.string))|\(fontKey(text.font))|\(text.fontSize)|\(text.bounds)|\(text.isWrapped)|\(text.alignmentMode)|\(text.truncationMode)|\(text.contentsScale)"
        if let value=textInk[key] {
            #if MAC_BEATS_RENDER_FIXTURE
            hits+=1
            #endif
            return value
        }
        #if MAC_BEATS_RENDER_FIXTURE
        defer {let elapsed=(ProcessInfo.processInfo.systemUptime-started)*1000;builds+=1;totalMs+=elapsed;maxMs=max(maxMs,elapsed)}
        #endif
        guard text.bounds.width>0,text.bounds.height>0 else{return .null}
        let attributed:NSMutableAttributedString
        if let source=text.string as? NSAttributedString {attributed=NSMutableAttributedString(attributedString:source)}
        else {attributed=NSMutableAttributedString(string:text.string as? String ?? "")}
        let range=NSRange(location:0,length:attributed.length)
        guard range.length>0 else{return .null}
        let font:CTFont
        if let value=text.font,CFGetTypeID(value as CFTypeRef)==CTFontGetTypeID() {font=CTFontCreateCopyWithAttributes(value as! CTFont,text.fontSize,nil,nil)}
        else if let value=text.font,CFGetTypeID(value as CFTypeRef)==CGFont.typeID {font=CTFontCreateWithGraphicsFont(value as! CGFont,text.fontSize,nil,nil)}
        else {font=CTFontCreateWithName((text.font as? String ?? "Helvetica") as CFString,text.fontSize,nil)}
        attributed.enumerateAttribute(.font,in:range){value,subrange,_ in if value==nil {attributed.addAttribute(.font,value:font,range:subrange)}}
        let paragraph=NSMutableParagraphStyle()
        switch text.alignmentMode {case .center:paragraph.alignment = .center;case .right:paragraph.alignment = .right;case .justified:paragraph.alignment = .justified;case .natural:paragraph.alignment = .natural;default:paragraph.alignment = .left}
        attributed.enumerateAttribute(.paragraphStyle,in:range){value,subrange,_ in if value==nil {attributed.addAttribute(.paragraphStyle,value:paragraph,range:subrange)}}
        let setter=CTFramesetterCreateWithAttributedString(attributed)
        let frame=CTFramesetterCreateFrame(setter,CFRange(),CGPath(rect:text.bounds,transform:nil),nil)
        let lines=CTFrameGetLines(frame) as! [CTLine]
        var origins=[CGPoint](repeating:.zero,count:lines.count);CTFrameGetLineOrigins(frame,CFRange(),&origins)
        var box=CGRect.null
        for (line,origin) in zip(lines,origins) {
            var ink=CTLineGetBoundsWithOptions(line,[.useGlyphPathBounds])
            if ink.isNull || ink.isEmpty {ink=CTLineGetImageBounds(line,nil)}
            if ink.isNull || ink.isEmpty {var ascent:CGFloat=0,descent:CGFloat=0;let width=CTLineGetTypographicBounds(line,&ascent,&descent,nil);ink=CGRect(x:0,y:-descent,width:width,height:ascent+descent)}
            box=box.union(ink.offsetBy(dx:origin.x,dy:origin.y))
        }
        // Color glyphs or unusually short frames can have no vector ink.
        // Keep those nonempty lyrics bounded instead of disabling the envelope.
        if box.isNull || box.isEmpty {box=text.bounds}
        // CATextLayer pixel coverage differs by subpixel quantization, not by
        // its full backing-frame padding. Keep one logical point for that ink.
        if !box.isNull && !box.isEmpty {box=box.insetBy(dx:-1,dy:-1)}
        if textInk.count>=512 {textInk.removeAll(keepingCapacity:true)};textInk[key]=box;return box
    }
    static func transformed(_ layer:CALayer,ink:CGRect,in root:CALayer)->CGRect {
        guard !layer.isHidden,layer.opacity>0.001,!ink.isNull,!ink.isEmpty else{return .null}
        return layer.convert(ink,to:root)
    }
    static func alpha(_ ink:CGRect,in viewport:CGRect)->Float {
        guard !ink.isNull,!ink.isEmpty else{return 1}
        let clearance=min(viewport.maxY-ink.maxY,ink.minY-viewport.minY)
        let band=min(CGFloat(90),max(48,ink.height*1.25))
        let p=min(CGFloat(1),max(0,(clearance-4)/band));return Float(p*p*(3-2*p))
    }
}

/// A gap displays the completed sentence as measured native words. Normal
/// scene recipes stay unchanged; only the resting sentence uses this fit.
@MainActor private struct LyricRestSentenceGeometry {
    var positions: [Int: CGPoint] = [:]
    var scale: CGFloat = 1
    init(indexes: [Int], width: (Int) -> CGFloat, fontSize: CGFloat, bounds: CGRect, centerY: CGFloat) {
        guard !indexes.isEmpty, bounds.width > 1, bounds.height > 1 else { return }
        let gap = fontSize * 0.26, limit = bounds.width * 0.78
        var rows: [[Int]] = [], current: [Int] = [], advance: CGFloat = 0
        for index in indexes {
            let next = max(1, width(index))
            if !current.isEmpty && advance + gap + next > limit { rows.append(current); current = []; advance = 0 }
            advance += (current.isEmpty ? 0 : gap) + next; current.append(index)
        }
        if !current.isEmpty { rows.append(current) }
        let advances = rows.map { row in row.reduce(CGFloat.zero) { $0 + max(1, width($1)) } + gap * CGFloat(max(0, row.count - 1)) }
        let step = max(1, fontSize * 1.65), fullHeight = step * CGFloat(rows.count)
        scale = min(1, limit / max(1, advances.max() ?? 1), bounds.height * 0.72 / max(1, fullHeight))
        let margin = min(24, bounds.height * 0.04), half = fullHeight * scale / 2
        let center = min(bounds.height - half - margin, max(half + margin, centerY))
        for (row, indexes) in rows.enumerated() {
            var x = bounds.midX - advances[row] * scale / 2
            let y = center + (CGFloat(rows.count - 1) / 2 - CGFloat(row)) * step * scale
            for index in indexes {
                let advance = max(1, width(index)) * scale
                positions[index] = CGPoint(x: x + advance / 2, y: y); x += advance + gap * scale
            }
        }
    }
}

/// Original kinetic scenes with cached glyphs and one visible-only frame clock.
/// Source updates change targets; elapsed-time integration controls every frame.
@MainActor
final class ConstellationRendererView: NSView {
    private final class Node {
        let root = CALayer(), text = CATextLayer(), star = CAShapeLayer(), halo = CAShapeLayer()
        var focus = 0.0, visibility = 0.0
        var baseSize: CGFloat = 24, width: CGFloat = 0
        var textInk = CGRect.null
        var cueProgress = 0.0
        var position = CGPoint.zero
        var destination = CGPoint.zero, velocity = CGPoint.zero
        var labelOffset = CGFloat.nan
        var labelPresence = 0.0, labelVisibility = 1.0
        var configured = ""
        init() {
            root.opacity = 0
            root.addSublayer(halo); root.addSublayer(star); root.addSublayer(text)
            root.allowsEdgeAntialiasing = true; star.allowsEdgeAntialiasing = true
            halo.allowsEdgeAntialiasing = true
            text.alignmentMode = .center; text.isWrapped = false
            text.truncationMode = .none
            text.minificationFilter = .trilinear; text.magnificationFilter = .linear
            text.shadowOffset = .zero; star.shadowOffset = .zero; halo.fillColor = nil
        }
    }
    private final class Edge {
        let first: Int, second: Int, layer = CAShapeLayer()
        var visibility = 0.0
        init(_ first: Int, _ second: Int) {
            self.first = first; self.second = second
            layer.lineCap = .round; layer.lineJoin = .round; layer.allowsEdgeAntialiasing = true
        }
    }
    private let scene = CALayer(), connections = CALayer(), labels = CALayer(), decoration = CALayer()
    private let editorial = EditorialLyricScene()
    private let guide = CAShapeLayer(), traveller = CAShapeLayer()
    private let rings = (0..<4).map { _ in CAShapeLayer() }
    private let spotlightCaptions = (0..<2).map { _ in CATextLayer() }
    private var spotlightCaptionKey = ""
    private var spotlightCaptionInk = [CGRect](repeating:.null,count:2)
    private var nodes: [Int: Node] = [:], edges: [String: Edge] = [:]
    private var activeEdges = Set<String>()
    private var state = LyricRenderState(words: [], activeIndex: -1, style: .constellation)
    private var indexes: [Int] = []
    private var renderingEnabled = false
    private var externalFrameDriving = false
    private var externalFrames = 0
    private var lastFrameDelta = 0.0
    nonisolated(unsafe) private var timer: BeatsDisplayFrameClock?
    private let workspaceNotifications = NSWorkspace.shared.notificationCenter
    private var lastTick = 0.0, phase = 0.0, scrollIndex = 0.0, smoothEnergy = 0.0, smoothBeat = 0.0, scenePresence = 1.0
    private var lastSize = CGSize.zero
    private var displayScale: CGFloat = 1
    private var glyphConfigurations = 0
    private var presentationViewport: NSRect?
    private var focusReference: LyricFocusReference?
    private var restMix = 0.0, restLineIndexes: [Int] = []
    private var contentBounds: NSRect { NSRect(origin: .zero, size: (presentationViewport ?? bounds).size) }
    private var sceneFrame: NSRect { presentationViewport ?? bounds }
    func setPresentationViewport(_ rect: NSRect?, focusReference: LyricFocusReference? = nil, updateScene: Bool = true) {
        guard presentationViewport != rect || self.focusReference != focusReference else { return }
        presentationViewport = rect; self.focusReference = focusReference; editorial.focusReference = focusReference; editorial.focusViewport = sceneFrame
        if updateScene { update(state) }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        scene.frame = sceneFrame; editorial.root.frame = sceneFrame
        CATransaction.commit()
    }
    var animationClockRunning: Bool { renderingEnabled && motion > 0 && state.playing && timer?.fireDate != .distantFuture }
    var retainedNodeCount: Int { state.style.usesEditorialScene ? editorial.retainedNodeCount : nodes.count }
    var sceneDiagnostics: [String: Any] {
        if state.style.usesEditorialScene {
            var diagnostics = editorial.sceneDiagnostics; diagnostics["frameClock"] = timer?.diagnostics ?? [:]; diagnostics["externalFrameDriving"] = externalFrameDriving; diagnostics["externalFrames"] = externalFrames; diagnostics["ownedClockRunning"] = timer?.isRunning ?? false; diagnostics["lastFrameDelta"] = lastFrameDelta; return diagnostics
        }
        return ["selectedIndexes": indexes, "retainedNodes": nodes.count, "compositionIteration":state.compositionIteration, "retainedEdges": edges.count,
         "outgoingNodes": nodes.filter { !indexes.contains($0.key) && $0.value.visibility > 0.01 }.count,
         "outgoingEdges": edges.filter { !activeEdges.contains($0.key) && $0.value.visibility > 0.01 }.count,
         "glyphConfigurations": glyphConfigurations, "frameClock": timer?.diagnostics ?? [:],
         "externalFrameDriving":externalFrameDriving,"externalFrames":externalFrames,"ownedClockRunning":timer?.isRunning ?? false,"lastFrameDelta":lastFrameDelta,"isLyricRest":state.isLyricRest,"hasActiveCue":state.hasActiveCue,"hasPresentedCue":state.hasPresentedCue,"isCueEndHold":state.isCueEndHold,"restMix":restMix,
         "restSentenceIndexes":restLineIndexes,"rootOpacity":scene.opacity,
         "activeEmphasisMax":nodes.values.map(\.focus).max() ?? 0,"wordFillMax":0,
         "activeGuideVisible":state.style == .spotlight && !guide.isHidden]
    }
    var nodePresentation: [Int: (position: CGPoint, visibility: Double)] {
        state.style.usesEditorialScene ? editorial.nodePresentation : nodes.mapValues { ($0.position, $0.visibility) }
    }
    var labelPresentation: [Int: (bounds: CGRect, opacity: Double)] {
        let u = max(0.1, contentBounds.width / 1600)
        return nodes.mapValues { node in
            let scale = node.text.transform.m11
            let width = min(contentBounds.width * 0.20, node.width * scale) + 8 * u
            let height = node.baseSize * scale * 1.1 + 6 * u
            return (CGRect(x: node.position.x - width / 2, y: node.position.y + node.text.position.y - height / 2,
                width: width, height: height), Double(node.root.opacity * node.text.opacity))
        }
    }
    var maximumTextContentsScale: CGFloat { state.style.usesEditorialScene ? editorial.maximumTextContentsScale : (nodes.values.map { $0.text.contentsScale }.max() ?? textContentsScale) }
    /// Read-only geometry for artwork clearance; never participates in layout.
    var artTextExclusionRects: [CGRect] { state.style.usesEditorialScene ? editorial.artTextExclusionRects : Array(labelPresentation.values.map(\.bounds)) }
    func typographyLayerSnapshot() -> CALayer { state.style.usesEditorialScene ? editorial.typographyLayerSnapshot() : Self.copyPresentation(labels) }
    func restTypographyLayerSnapshot() -> CALayer { state.style.usesEditorialScene ? editorial.restTypographyLayerSnapshot() : Self.copyPresentation(labels) }
    /// A finite parent handoff fades letters while the original illustration
    /// and its display clock continue. Geometry and cached glyphs stay intact.
    func setTypographyHandoffOpacity(_ value: Double) {
        let alpha = Float(min(1,max(0,value)))
        CATransaction.begin();CATransaction.setDisableActions(true)
        labels.opacity = alpha; editorial.setTypographyHandoffOpacity(alpha)
        CATransaction.commit()
    }
    /// Actual retained illustration only, with text/word-paper excluded.
    func artworkLayerSnapshot() -> CALayer {
        let result=CALayer();result.frame=bounds
        let region=CALayer();region.frame=sceneFrame;region.masksToBounds=true
        if state.style.usesEditorialScene {region.addSublayer(editorial.artworkLayerSnapshot())}
        else {region.addSublayer(Self.copyPresentation(decoration));region.addSublayer(Self.copyPresentation(connections))}
        result.addSublayer(region);return result
    }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); setup() }
    required init?(coder: NSCoder) { super.init(coder: coder); setup() }
    deinit { timer?.invalidate(); workspaceNotifications.removeObserver(self) }
    private func setup() {
        wantsLayer = true; layer?.isOpaque = false; layer?.backgroundColor = NSColor.clear.cgColor
        layer?.addSublayer(scene)
        layer?.addSublayer(editorial.root); editorial.root.isHidden = true
        scene.masksToBounds = true; editorial.root.masksToBounds = true
        scene.addSublayer(decoration); scene.addSublayer(connections); scene.addSublayer(labels)
        decoration.addSublayer(guide); rings.forEach { decoration.addSublayer($0) }; decoration.addSublayer(traveller)
        for caption in spotlightCaptions {decoration.addSublayer(caption);caption.alignmentMode = .center;caption.isWrapped=false;caption.truncationMode = .none;caption.isHidden=true}
        ([guide, traveller] + rings).forEach {
            $0.lineCap = .round; $0.lineJoin = .round; $0.allowsEdgeAntialiasing = true
        }
        timer = BeatsDisplayFrameClock(view: self, paused: true) { [weak self] ticker in
            guard let self else { ticker.invalidate(); return }
            self.tick()
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }
    override func layout() {
        super.layout()
        guard lastSize != contentBounds.size else { return }
        if state.style.usesEditorialScene {
            editorial.update(state, bounds: contentBounds, displayScale: displayScale)
            lastSize = contentBounds.size
            render(delta: 0, settled: !renderingEnabled || !state.playing || motion == 0, time: phase)
        } else { configureNodes(); render(delta: 0, settled: !renderingEnabled || !state.playing || motion == 0, time: phase) }
    }
    /// Glyph layers are cached at the owning display's scale plus the scene's
    /// largest text transform. Active words therefore never magnify a 1x cache.
    func setRenderingScreen(_ screen: NSScreen) { timer?.setScreenOverride(screen) }
    func setDisplayScale(_ scale: CGFloat) {
        let next = LyricRenderQuality.scale(scale)
        guard next != displayScale else { return }
        displayScale = next
        editorial.setDisplayScale(next)
        applyScale(to: scene)
        if !state.style.usesEditorialScene { configureNodes() }
    }
    private func applyScale(to layer: CALayer) {
        layer.contentsScale = displayScale * (layer is CAShapeLayer ? 2 : 1)
        layer.rasterizationScale = displayScale
        layer.sublayers?.forEach { applyScale(to: $0) }
        if let mask = layer.mask { applyScale(to: mask) }
    }
    private var textContentsScale: CGFloat {
        let magnification: CGFloat
        switch state.style {
        case .constellation: magnification = 2.45
        case .orbit: magnification = 2.85
        case .cascade: magnification = 1.83
        case .ripple: magnification = 2.92
        case .spotlight: magnification = 1.55
        case .ribbon: magnification = 1.65
        default: magnification = 1
        }
        return min(12, displayScale * magnification)
    }
    private var motion: Double { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : unit(state.animationIntensity) }
    @objc private func motionPreferenceChanged() { schedule(); render(delta: 0, settled: true, time: phase) }
    private func schedule() {
        timer?.refreshDisplay()
        timer?.fireDate = !externalFrameDriving && renderingEnabled && !isHiddenOrHasHiddenAncestor && state.words.indices.contains(state.activeIndex) && state.playing && motion > 0 ? Date() : .distantFuture
        lastTick = ProcessInfo.processInfo.systemUptime
    }
    /// The owning lyric canvas samples timestamps, artwork and native movement
    /// in order on one display callback. Standalone native views keep their link.
    func setExternalFrameDriving(_ enabled: Bool) {
        guard externalFrameDriving != enabled else { return }
        externalFrameDriving = enabled; schedule()
    }
    func sampleExternalFrame(at uptime: TimeInterval) {
        guard externalFrameDriving, renderingEnabled, !isHiddenOrHasHiddenAncestor, uptime.isFinite, uptime > lastTick else { return }
        externalFrames += 1; advanceFrame(at: uptime, external: true)
    }
    /// A new style enters behind its owner's crossfade in its coherent live
    /// pose. Ordinary word/line changes continue through retained motion.
    func prepareStylePresentation() {
        render(delta: 0, settled: true, time: phase)
        lastTick = ProcessInfo.processInfo.systemUptime
    }
    func setRenderingEnabled(_ enabled: Bool) {
        guard renderingEnabled != enabled else { return }
        renderingEnabled = enabled; schedule()
        if enabled { render(delta: 0, settled: false, time: phase) }
        else { scene.removeAllAnimations(); nodes.values.forEach { $0.root.removeAllAnimations() } }
    }
    func update(_ next: LyricRenderState) {
        let song = next.words != state.words, style = next.style != state.style || (next.style == .blueLock && next.blueLockDesign != state.blueLockDesign), index = next.activeIndex != state.activeIndex, rest = next.isLyricRest != state.isLyricRest
        let motionDelta=next.playbackTime-state.playbackTime
        let symbolReplacement = !style && !next.isUntimed && !state.isUntimed && motionDelta >= -0.1 && motionDelta <= 0.8 &&
            (next.isLyricRest && next.words==LyricRenderState.musicRestWords) != (state.isLyricRest && state.words==LyricRenderState.musicRestWords)
        let layout = style || next.fontName != state.fontName || next.fontScale != state.fontScale || next.typographyReferenceSize != state.typographyReferenceSize || next.designIteration != state.designIteration || next.styleRefinement != state.styleRefinement || next.compositionIteration != state.compositionIteration || next.sceneRefinement != state.sceneRefinement || next.wordArtRefinement != state.wordArtRefinement || next.expandedContext != state.expandedContext || next.isUntimed != state.isUntimed || next.lightBackground != state.lightBackground
        let scheduling = next.playing != state.playing || next.animationIntensity != state.animationIntensity ||
            next.words.indices.contains(next.activeIndex) != state.words.indices.contains(state.activeIndex)
        let seek = abs(next.activeIndex - state.activeIndex) > 3
        if song {
            nodes.values.forEach { $0.root.removeFromSuperlayer() }; nodes.removeAll()
            edges.values.forEach { $0.layer.removeFromSuperlayer() }; edges.removeAll(); activeEdges.removeAll()
            if !symbolReplacement {phase = next.playbackTime.isFinite ? next.playbackTime : 0}
        }
        if next.isLyricRest && (rest || song || index), next.words.indices.contains(next.activeIndex) {
            let line = next.words[next.activeIndex].lineID
            restLineIndexes = next.words.indices.filter { next.words[$0].lineID == line }
        }
        if song || style { restMix = 0 }
        state = next; if state.isLyricRest { state.progress = 0 }
        scene.isHidden = state.style.usesEditorialScene
        editorial.root.isHidden = !state.style.usesEditorialScene
        if song || style || seek { scrollIndex = Double(state.activeIndex); scenePresence = song ? 0 : 0.2 }
        if state.style.usesEditorialScene {
            editorial.update(state, bounds: contentBounds, displayScale: displayScale)
            lastSize = contentBounds.size
            if scheduling { schedule() }
            if !renderingEnabled || motion == 0 {render(delta:0,settled:true,time:phase)}
            else if !state.playing {render(delta:0,settled:song||style||seek||layout,time:phase)}
            else if song || style { render(delta: 0, settled: false, time: phase) }
            return
        }
        if index || rest || song || style || lastSize != contentBounds.size { selectIndexes() }
        if layout || rest || song || index || lastSize != contentBounds.size { configureNodes() }
        if scheduling { schedule() }
        if !renderingEnabled || motion == 0 || !state.playing { render(delta: 0, settled: true, time: phase) }
        else if song || style { render(delta: 0, settled: false, time: phase) }
    }
    /// Clock-only changes never rebuild glyphs, paths or visible indexes.
    func updatePlaybackSample(_ next: LyricRenderState) {
        state.progress = next.progress; state.playbackTime = next.playbackTime
        state.energy = next.energy; state.bass = next.bass; state.beat = next.beat
        editorial.updatePlaybackSample(next)
        if motion == 0 { render(delta: 0, settled: true, time: phase) }
    }
    #if MAC_BEATS_RENDER_FIXTURE
    var motionPhaseFixture: Double {phase}
    var fixtureContextInkMetrics:[String:Double] {LyricContextInkBounds.metrics}
    /// Deterministic native-frame integration for motion continuity regressions.
    func sampleFixtureFrame(delta: Double, settled: Bool, time: Double) { render(delta: delta, settled: settled, time: time) }
    func fixtureGlyphLayers() -> [Int: CALayer] {
        if state.style.usesEditorialScene { return editorial.fixtureGlyphLayers() }
        return Dictionary(uniqueKeysWithValues: indexes.compactMap { index in
            guard let node = nodes[index] else { return nil }
            let group = CALayer(); group.opacity = node.root.opacity
            group.addSublayer(Self.copyPresentation(node.text))
            return (index, group)
        })
    }
    #endif
    private func tick() {
        advanceFrame(at: ProcessInfo.processInfo.systemUptime)
    }
    private func advanceFrame(at now: TimeInterval, external: Bool = false) {
        guard renderingEnabled, !isHiddenOrHasHiddenAncestor else { timer?.fireDate = .distantFuture; return }
        guard now.isFinite else { return }
        let elapsed = now - lastTick
        guard !external || elapsed > 0 else { return }
        let delta = external ? elapsed : min(0.05, max(0.001, elapsed))
        lastTick = now; lastFrameDelta = delta; phase += delta; render(delta: delta, settled: false, time: phase)
    }
    private func selectIndexes() {
        guard state.words.indices.contains(state.activeIndex) else { indexes = []; activeEdges.removeAll(); return }
        let next: [Int]
        if state.isLyricRest { next = restLineIndexes }
        else {
            let lower: Int, upper: Int
            if state.style == .constellation {
                lower = max(0, (state.activeIndex / 10) * 10 - 4); upper = min(state.words.count - 1, lower + 17)
            } else if state.style == .spotlight && state.compositionIteration>=2 { lower=state.activeIndex; upper=state.activeIndex }
            else {
                let radius = state.style == .spotlight ? 1 : (state.style == .cascade ? 3 : 4)
                lower=max(0,state.activeIndex-radius); upper=min(state.words.count-1,state.activeIndex+radius)
            }
            next = Array(lower...upper)
        }
        let previous = Set(indexes)
        let changingGroup = state.style == .constellation && !indexes.isEmpty && indexes != next
        indexes = next
        for index in indexes where nodes[index] == nil {
            let node = Node(); nodes[index] = node; labels.addSublayer(node.root)
            node.destination = constellationPoint(index)
            node.position = node.destination
            if changingGroup {
                node.position.x += contentBounds.width * 0.085
                node.position.y += contentBounds.height * (hash(index + 41) > 0.5 ? 0.035 : -0.035)
            }
            applyScale(to: node.root)
        }
        let keep = Set(indexes)
        if state.style == .constellation {
            for (index, node) in nodes {
                if keep.contains(index) { node.destination = constellationPoint(index) }
                else if previous.contains(index) {
                    // Keep the outgoing page alive while its paths and labels
                    // leave together. Repeated cues never restart this journey.
                    node.destination = CGPoint(x: node.position.x - contentBounds.width * 0.085,
                        y: node.position.y + contentBounds.height * (hash(index + 11) > 0.5 ? 0.045 : -0.045))
                }
            }
            selectConnections()
        }
        for (index, node) in nodes where !keep.contains(index) && node.visibility < 0.005 {
            node.root.removeFromSuperlayer(); nodes.removeValue(forKey: index)
        }
    }
    private func selectConnections() {
        activeEdges.removeAll(keepingCapacity: true)
        for (offset, index) in indexes.enumerated() {
            for step in [1, 3] where offset + step < indexes.count {
                let other = indexes[offset + step]
                let a = constellationPoint(index), b = constellationPoint(other)
                if step == 3 && hypot(b.x - a.x, b.y - a.y) > contentBounds.width * 0.28 { continue }
                let key = "\(index):\(other)"; activeEdges.insert(key)
                if edges[key] == nil {
                    let edge = Edge(index, other); edges[key] = edge; connections.addSublayer(edge.layer)
                }
            }
        }
    }
    private func configureNodes() {
        let u = max(0.1, state.typographySize(fallback: contentBounds.size).width / 1600), scale = CGFloat(max(0.45, min(1.8, state.fontScale)))
        for (index, node) in nodes {
            guard state.words.indices.contains(index) else { continue }
            if lastSize != contentBounds.size && state.style == .constellation && indexes.contains(index) {
                node.destination = constellationPoint(index)
            }
            if node.text.contentsScale != textContentsScale {
                node.text.contentsScale = textContentsScale
                node.text.setNeedsDisplay()
            }
            let base: CGFloat
            switch state.style {
            case .constellation: base = 29 + hash(index + 7) * 4
            case .orbit: base = 40
            case .cascade: base = 55
            case .ripple: base = 38
            case .spotlight: base = 112
            case .ribbon: base = 48
            default: base = 24
            }
            let size = base * u * scale, text = state.words[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
            let token = "\(text)|\(state.fontName)|\(size)|\(state.style.rawValue)"
            guard node.configured != token else { continue }
            glyphConfigurations += 1
            node.configured = token; node.baseSize = size
            let font = selectedFont(size: size, bold: state.style != .constellation && state.style != .orbit)
            node.width = (text as NSString).size(withAttributes: [.font: font]).width
            node.text.string = text; node.text.font = CTFontCreateWithName(font.fontName as CFString, size, nil); node.text.fontSize = size
            node.text.bounds = CGRect(x: 0, y: 0, width: ceil(node.width + size * 0.7), height: ceil(size * 1.5))
            node.textInk = LyricContextInkBounds.ink(node.text)
            node.star.path = sparkle(radius: 7.5 * u)
            node.halo.path = CGPath(ellipseIn: CGRect(x: -14 * u, y: -14 * u, width: 28 * u, height: 28 * u), transform: nil)
            node.halo.lineWidth = 0.7 * u
        }
        lastSize = contentBounds.size
        configureSpotlightCaptions()
    }
    private func configureSpotlightCaptions() {
        guard state.style == .spotlight && state.compositionIteration>=2, state.words.indices.contains(state.activeIndex) else{return}
        let line=state.words[state.activeIndex].lineID
        let texts=[state.words.filter{$0.lineID==line}.map(\.text).joined(separator:" "),state.words.filter{$0.lineID==line+1}.map(\.text).joined(separator:" ")]
        let nominal=max(12,28*state.typographySize(fallback:contentBounds.size).width/1600)*CGFloat(state.fontScale)
        let key="\(texts)|\(nominal)|\(contentBounds.width)|\(displayScale)"
        guard key != spotlightCaptionKey else{return};spotlightCaptionKey=key
        for (i,caption) in spotlightCaptions.enumerated(){let source=texts[i],base=selectedFont(size:nominal,bold:false),width=(source as NSString).size(withAttributes:[.font:base]).width
            let size=nominal*min(1,contentBounds.width*0.76/max(1,width)),font=selectedFont(size:size,bold:false)
            caption.string=source;caption.font=CTFontCreateWithName(font.fontName as CFString,size,nil);caption.fontSize=size
            caption.bounds=CGRect(x:0,y:0,width:contentBounds.width*0.80,height:size*1.5);caption.contentsScale=displayScale*1.8;spotlightCaptionInk[i]=LyricContextInkBounds.ink(caption)
        }
    }
    private func render(delta: Double, settled: Bool, time: Double) {
        guard contentBounds.width > 1, contentBounds.height > 1 else { return }
        if state.style.usesEditorialScene {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            editorial.render(delta: delta, settled: settled, time: time, motion: motion)
            editorial.root.frame = sceneFrame
            CATransaction.commit()
            return
        }
        let selected = Set(indexes), coefficient = settled ? 1 : 1 - exp(-delta * 12), motion = self.motion
        restMix += ((state.isLyricRest ? 1.0 : 0.0) - restMix) * coefficient
        let restGeometry = restMix > 0.0001 ? LyricRestSentenceGeometry(indexes: restLineIndexes.filter { nodes[$0] != nil },
            width: { nodes[$0]?.width ?? 0 }, fontSize: nodes.values.map(\.baseSize).max() ?? 40, bounds: contentBounds, centerY: focusY(0.47)) : nil
        let presenceCoefficient = settled ? 1 : 1 - exp(-delta * (state.style == .constellation ? 4.2 : state.style == .spotlight ? 26:12))
        let t = motion > 0 ? time : 0
        smoothEnergy += (unit(state.energy) - smoothEnergy) * (settled ? 1 : 1 - exp(-delta * 8))
        smoothBeat += (unit(state.beat) - smoothBeat) * (settled ? 1 : 1 - exp(-delta * 15))
        scrollIndex += (Double(state.activeIndex) - scrollIndex) * coefficient; scenePresence += (1 - scenePresence) * coefficient
        let u = max(0.1, contentBounds.width / 1600)
        let bright = state.lightBackground ? state.primary : (state.primary.blended(withFraction: 0.30, of: .white) ?? state.primary)
        let white = state.lightBackground ? state.primary : (state.primary.blended(withFraction: 0.84, of: .white) ?? .white)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        scene.frame = sceneFrame; connections.frame = contentBounds; labels.frame = contentBounds; decoration.frame = contentBounds
        scene.opacity = state.words.indices.contains(state.activeIndex) ? Float(unit(state.opacity) * scenePresence) : 0
        var positions: [Int: CGPoint] = [:]
        for (index, node) in nodes {
            if state.hasPresentedCue && index == state.activeIndex { node.cueProgress = unit(state.progress) }
            node.focus += ((state.hasPresentedCue && index == state.activeIndex ? 1.0 : 0.0) - node.focus) * coefficient
            node.visibility += ((selected.contains(index) ? 1.0 : 0.0) - node.visibility) * presenceCoefficient
            if state.style == .constellation {
                let reveal = unit((node.visibility - 0.25) / 0.65)
                let labelTarget = selected.contains(index) ? (state.hasPresentedCue && index == state.activeIndex ? 1 : reveal * reveal * (3 - 2 * reveal)) : 0
                node.labelPresence += (labelTarget - node.labelPresence) * (settled ? 1 : 1 - exp(-delta * 10))
            }
            let f = node.focus, relative = Double(index) - scrollIndex, distance = abs(Double(index - state.activeIndex))
            var target = location(index: index, relative: relative, focus: f, time: t, drift: motion * (1 + smoothEnergy * 0.65))
            if let restGeometry, let restTarget = restGeometry.positions[index] {
                target.x += (restTarget.x-target.x)*restMix; target.y += (restTarget.y-target.y)*restMix
            }
            if state.style == .constellation && !settled {
                // A critically damped path preserves both position and velocity
                // when another page arrives before this movement has settled.
                move(node, toward: target, delta: delta)
            } else {
                let p = settled ? 1 : coefficient
                node.position.x += (target.x - node.position.x) * p; node.position.y += (target.y - node.position.y) * p
                if settled { node.velocity = .zero }
            }
            node.root.position = node.position; node.root.opacity = Float(node.visibility);node.root.zPosition=state.style == .spotlight && state.hasPresentedCue && index == state.activeIndex ? 100:0;positions[index] = node.position
            var scale: Double, alpha: Double
            switch state.style {
            case .constellation:
                scale = 1 + f * (1.25 + sin(node.cueProgress * .pi) * 0.10 + smoothBeat * 0.06)
                alpha = 0.56 + max(0, 1 - distance / 5) * 0.10 + f * 0.44
                node.text.position = CGPoint(x: 0, y: (node.position.y > contentBounds.height * 0.49 ? -1 : 1) * (node.baseSize * scale * 0.73 + 10 * u))
            case .orbit: scale = 0.90 + f * 1.95; alpha = 0.62 + f * 0.38; node.text.position = .zero
            case .cascade: scale = 0.78 + f * 1.05; alpha = max(0, 0.82 - abs(relative) * 0.12) + f * 0.18; node.text.position = .zero
            case .ripple: scale = 0.92 + f * 2.0; alpha = 0.58 + f * 0.42; node.text.position = .zero
            case .spotlight: scale = state.compositionIteration>=2 ? 0.92+f*0.58 : 0.38+f*1.17; alpha = state.compositionIteration>=2 ? 1 : max(0.48,0.64-distance*0.06)+f*0.36; node.text.position = .zero
            case .ribbon: scale = 0.85 + f * 0.80; alpha = max(0.50, 0.80 - abs(relative) * 0.065) + f * 0.20; node.text.position = CGPoint(x: 0, y: 16 * u)
            default: scale = 1; alpha = 1
            }
            if let restGeometry, restGeometry.positions[index] != nil {
                scale += (Double(restGeometry.scale)-scale)*restMix; alpha += (0.9-alpha)*restMix
                node.text.position.x *= 1-restMix; node.text.position.y *= 1-restMix
            }
            let normalMaximum = contentBounds.width * (state.style == .constellation ? 0.20 : (state.style == .spotlight ? 0.62 : 0.40))
            let maximum = restGeometry?.positions[index] == nil ? normalMaximum : normalMaximum + (contentBounds.width*0.78-normalMaximum)*restMix
            let safeScale = min(scale, Double(maximum / max(1, node.width)))
            node.text.transform = CATransform3DMakeScale(safeScale, safeScale, 1); node.text.opacity = Float(max(0, min(1, alpha)))
            // Keep the album hue in context words and a clean, bright glyph
            // core on the sung word. Glow never substitutes for text contrast.
            node.text.foregroundColor = (state.style == .constellation
                ? (state.lightBackground ? bright : (bright.blended(withFraction: f * 0.84, of: .white) ?? bright)) : white).cgColor
            node.text.shadowColor = state.primary.cgColor; node.text.shadowOpacity = state.lightBackground ? 0 : Float(f * (0.62 + smoothEnergy * 0.12)); node.text.shadowRadius = (20 + smoothEnergy * 10) * u
            let graph = state.style == .constellation
            node.star.isHidden = !graph; node.halo.isHidden = !graph
            node.star.fillColor = bright.cgColor; node.star.shadowColor = state.primary.cgColor
            node.star.shadowOpacity = Float(0.50 + f * 0.40); node.star.shadowRadius = (8 + f * 6) * u; node.star.opacity = Float((0.85 + f * 0.15)*(1-restMix))
            let starScale = 0.7 + f * 0.68 + motion * smoothBeat * 0.08
            node.star.transform = CATransform3DMakeRotation(sin(t * 0.28 + Double(index)) * 0.10 * motion, 0, 0, 1)
            node.star.transform = CATransform3DScale(node.star.transform, starScale, starScale, 1)
            node.halo.strokeColor = bright.cgColor; node.halo.opacity = Float(f * 0.65 * (1-restMix))
        }
        if state.style == .constellation { resolveLabels(coefficient: coefficient, delta: delta, settled: settled) }
        if state.hasTypographyReference, (focusReference?.progress ?? 0) > 0 {
            for (index,node) in nodes where index != state.activeIndex {
                node.text.opacity *= LyricContextInkBounds.alpha(LyricContextInkBounds.transformed(node.text,ink:node.textInk,in:scene),in:contentBounds)
            }
        }
        renderConnections(positions: positions, time: t, motion: motion, coefficient: presenceCoefficient)
        renderDecoration(time: t, motion: motion, bright: bright)
        if state.hasTypographyReference, (focusReference?.progress ?? 0) > 0 {
            for (index,caption) in spotlightCaptions.enumerated() where !caption.isHidden {caption.opacity *= LyricContextInkBounds.alpha(LyricContextInkBounds.transformed(caption,ink:spotlightCaptionInk[index],in:scene),in:contentBounds)}
        }
        if !state.hasPresentedCue && state.style == .spotlight {
            guide.isHidden = true; traveller.isHidden = true; spotlightCaptions.forEach { $0.isHidden = true }
        }
        for (index, node) in nodes where !selected.contains(index) && node.visibility < 0.005 {
            node.root.removeFromSuperlayer(); nodes.removeValue(forKey: index)
        }
        CATransaction.commit()
    }
    private func move(_ node: Node, toward target: CGPoint, delta: Double) {
        let frequency = 7.5, decay = exp(-frequency * delta)
        func axis(_ position: CGFloat, _ velocity: CGFloat, _ target: CGFloat) -> (CGFloat, CGFloat) {
            let difference = Double(position - target)
            let step = (Double(velocity) + frequency * difference) * delta
            return (target + CGFloat((difference + step) * decay), CGFloat((Double(velocity) - frequency * step) * decay))
        }
        let x = axis(node.position.x, node.velocity.x, target.x), y = axis(node.position.y, node.velocity.y, target.y)
        node.position = CGPoint(x: x.0, y: y.0); node.velocity = CGPoint(x: x.1, y: y.1)
    }
    private func focusY(_ fraction: CGFloat) -> CGFloat {
        guard state.hasTypographyReference, let focusReference else { return contentBounds.height * fraction }
        return focusReference.localY(fraction, in: sceneFrame, clearance: min(110, contentBounds.height * 0.16))
    }
    private func location(index: Int, relative: Double, focus: Double, time: Double, drift: Double) -> CGPoint {
        let w = contentBounds.width, h = contentBounds.height, u = w / 1600, center = CGPoint(x: contentBounds.width * 0.5, y: focusY(0.47))
        switch state.style {
        case .constellation:
            let p = nodes[index]?.destination ?? constellationPoint(index), seed = Double(hash(index + 29)) * .pi * 2
            return CGPoint(x: p.x + sin(time * 0.42 + seed) * 7 * u * drift, y: p.y + cos(time * 0.35 + seed * 1.7) * 5 * u * drift)
        case .orbit:
            let a = relative * 0.73 + time * 0.065 * drift
            return CGPoint(x: center.x + cos(a) * w * 0.255 * (1 - focus), y: center.y + sin(a) * h * 0.17 * (1 - focus))
        case .cascade: return CGPoint(x: w * 0.45 + relative * w * 0.035, y: center.y - relative * h * 0.075 + sin(time * 0.6) * 3 * u * drift)
        case .ripple:
            let slot = relative < 0 ? relative + 4 : relative + 3
            let a = slot / 8 * .pi * 2 + time * 0.035 * drift
            let radius = min(w * 0.18, h * 0.25)
            return CGPoint(x: center.x + cos(a) * radius * (1 - focus), y: center.y + sin(a) * radius * (1 - focus))
        case .spotlight:
            if state.compositionIteration>=2 {return CGPoint(x:center.x,y:center.y+(1-focus)*(index<state.activeIndex ? 1:-1)*h*0.045)}
            let side = relative == 0 ? 0 : (relative < 0 ? -1.0 : 1.0)
            return CGPoint(x: center.x + side * w * 0.19 * (1 - focus), y: center.y - relative * h * 0.17 + sin(time * 0.38) * 2 * u * drift)
        case .ribbon: return CGPoint(x: center.x + relative * w * 0.135, y: center.y + sin(relative * 0.78 + time * 0.50 * drift) * h * 0.052)
        default: return center
        }
    }
    private func constellationPoint(_ index: Int) -> CGPoint {
        let slots: [CGPoint] = [.init(x: 0.04, y: 0.72), .init(x: 0.11, y: 0.18), .init(x: 0.25, y: 0.42), .init(x: 0.34, y: 0.88), .init(x: 0.48, y: 0.55), .init(x: 0.43, y: 0.10), .init(x: 0.62, y: 0.92), .init(x: 0.63, y: 0.17), .init(x: 0.84, y: 0.25), .init(x: 0.95, y: 0.88), .init(x: 0.78, y: 0.61), .init(x: 0.54, y: 0.30), .init(x: 0.12, y: 0.56), .init(x: 0.91, y: 0.04), .init(x: 0.30, y: 0.12), .init(x: 0.71, y: 0.40), .init(x: 0.49, y: 0.81), .init(x: 0.07, y: 0.92), .init(x: 0.90, y: 0.58), .init(x: 0.24, y: 0.74), .init(x: 0.68, y: 0.71), .init(x: 0.36, y: 0.58), .init(x: 0.80, y: 0.05), .init(x: 0.03, y: 0.37)]
        let p = slots[max(0, index - (indexes.first ?? 0)) % slots.count]
        return CGPoint(x: contentBounds.width * (0.18 + p.x * 0.64), y: focusY(0.33 + p.y * 0.30))
    }
    private func resolveLabels(coefficient: Double, delta: Double, settled: Bool) {
        let u = max(0.1, contentBounds.width / 1600)
        var occupied: [CGRect] = []
        let order = nodes.keys.filter { nodes[$0]!.visibility > 0.04 }.sorted { a, b in
            if a == state.activeIndex { return true }
            if b == state.activeIndex { return false }
            if indexes.contains(a) != indexes.contains(b) { return indexes.contains(a) }
            let distanceA = abs(a - state.activeIndex), distanceB = abs(b - state.activeIndex)
            return distanceA == distanceB ? a < b : distanceA < distanceB
        }
        for index in order {
            guard let node = nodes[index] else { continue }
            let scale = node.text.transform.m11
            let width = min(contentBounds.width * 0.20, node.width * scale) + 8 * u
            let height = node.baseSize * scale * 1.1 + 6 * u
            let base = node.text.position.y
            var chosen = base
            for shift in [0.0, 20, -20, 40, -40, 60, -60, 80, -80] {
                let offset = min(focusY(0.70) - node.position.y, max(focusY(0.31) - node.position.y, base + shift * u))
                let rect = CGRect(x: node.position.x - width / 2, y: node.position.y + offset - height / 2, width: width, height: height)
                chosen = offset
                if !occupied.contains(where: { $0.intersects(rect) }) { break }
            }
            if !node.labelOffset.isFinite { node.labelOffset = chosen }
            node.labelOffset += (chosen - node.labelOffset) * coefficient
            node.text.position.y = node.labelOffset
            // Reserve the actual displayed label contentBounds, rather than a future
            // collision-free target. Paths may cross freely; words fade until
            // their gliding positions leave room for readable text.
            let actual = CGRect(x: node.position.x - width / 2, y: node.position.y + node.labelOffset - height / 2, width: width, height: height)
            let targetVisibility = index == state.activeIndex || !occupied.contains(where: { $0.intersects(actual) }) ? 1.0 : 0.0
            let fade = settled ? 1 : 1 - exp(-delta * (targetVisibility == 0 ? 28 : 7))
            node.labelVisibility += (targetVisibility - node.labelVisibility) * fade
            node.text.opacity *= Float(node.labelPresence * node.labelVisibility)
            if node.labelPresence * node.labelVisibility * node.visibility > 0.15 { occupied.append(actual) }
        }
    }
    private func renderConnections(positions: [Int: CGPoint], time: Double, motion: Double, coefficient: Double) {
        guard state.style == .constellation else { connections.isHidden = true; return }
        connections.isHidden = false
        let u = max(0.1, contentBounds.width / 1600)
        for (key, edge) in edges {
            let selected = activeEdges.contains(key)
            edge.visibility += ((selected ? 1.0 : 0.0) - edge.visibility) * coefficient
            guard let a = positions[edge.first], let b = positions[edge.second],
                  edge.visibility > 0.004 else {
                edge.layer.opacity = 0
                if !selected { edge.layer.removeFromSuperlayer(); edges.removeValue(forKey: key) }
                continue
            }
            let length = hypot(b.x - a.x, b.y - a.y)
            let path = CGMutablePath(); path.move(to: a)
            let normal = CGPoint(x: -(b.y - a.y) / max(1, length), y: (b.x - a.x) / max(1, length))
            for n in 1...20 {
                let p = Double(n) / 20
                let wave = sin(p * .pi) * sin(p * .pi * 3 - time * 1.8 + Double(edge.first)) * (1.8 + smoothEnergy * 4 + smoothBeat * 1.5) * motion * u
                path.addLine(to: CGPoint(x: a.x + (b.x - a.x) * p + normal.x * wave, y: a.y + (b.y - a.y) * p + normal.y * wave))
            }
            let line = edge.layer, active = state.hasPresentedCue && (edge.first == state.activeIndex || edge.second == state.activeIndex)
            let presence = min(nodes[edge.first]?.visibility ?? 0, nodes[edge.second]?.visibility ?? 0)
            line.contentsScale = displayScale; line.path = path; line.fillColor = nil
            line.strokeColor = state.primary.cgColor; line.lineWidth = max(0.6, u * (active ? 1.05 : 0.85))
            line.opacity = Float((active ? 0.72 : 0.40) * edge.visibility * presence)
            line.strokeStart = selected ? 0 : CGFloat((1 - edge.visibility) * 0.5)
            line.strokeEnd = selected ? CGFloat(0.15 + edge.visibility * 0.85) : 1
            line.shadowColor = state.primary.cgColor; line.shadowRadius = 4 * u; line.shadowOpacity = active ? 0.25 : 0
        }
    }
    private func renderDecoration(time: Double, motion: Double, bright: NSColor) {
        let w = contentBounds.width, h = contentBounds.height, u = max(0.1, w / 1600), c = CGPoint(x: contentBounds.width * 0.5, y: focusY(0.47))
        let anchored = state.hasTypographyReference && (focusReference?.progress ?? 0) > 0
        guide.isHidden = true; traveller.isHidden = true; rings.forEach { $0.isHidden = true };spotlightCaptions.forEach{$0.isHidden=true}
        if state.style == .orbit || state.style == .ripple {
            let count = state.style == .orbit ? 2 : 4
            for i in 0..<count {
                let ring = rings[i]; ring.isHidden = false
                let wave = state.style == .ripple ? (Double(i) + (time * 0.28 * motion).truncatingRemainder(dividingBy: 1)) / 4 : Double(i) * 0.32 + 0.68
                let radius = min(w * 0.22, h * 0.30) * wave
                let rx = state.style == .ripple ? radius : w * 0.26 * wave, ry = state.style == .ripple ? radius : h * 0.18 * wave
                ring.path = CGPath(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2), transform: nil)
                ring.fillColor = nil; ring.strokeColor = state.primary.cgColor; ring.lineWidth = u * 1.1; ring.opacity = Float(state.style == .ripple ? (1 - wave) * 0.50 : 0.30)
            }
            if state.style == .orbit {
                let a = time * 0.28 * motion
                traveller.isHidden = false; traveller.path = sparkle(radius: 6 * u); traveller.position = CGPoint(x: c.x + cos(a) * w * 0.26, y: c.y + sin(a) * h * 0.18)
            }
        } else if state.style == .ribbon {
            let path = CGMutablePath()
            for n in 0...90 {
                let p = Double(n) / 90, x = w * (0.12 + Double(n) / 90 * 0.76), y = c.y + sin((Double(n) / 90 - 0.5) * 5.8 + time * 0.5 * motion) * h * 0.052 - 20 * u
                if p == 0 { path.move(to: .init(x: x, y: y)) } else { path.addLine(to: .init(x: x, y: y)) }
            }
            guide.isHidden = false; guide.path = path; guide.fillColor = nil; guide.strokeColor = state.primary.cgColor; guide.lineWidth = 1.1 * u; guide.opacity = 0.38
        } else if state.style == .cascade {
            let path = CGMutablePath()
            for i in 0..<5 {
                let x = w * (0.29 + Double(i) * 0.075), y = h * (0.65 - Double(i) * 0.09)
                path.move(to: CGPoint(x: x - 7 * u, y: y + 12 * u)); path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x + 10 * u, y: y + 4 * u))
            }
            guide.isHidden = false; guide.path = path; guide.fillColor = nil; guide.strokeColor = state.primary.cgColor
            guide.lineWidth = 1.8 * u; guide.opacity = 0.24
        } else if state.style == .spotlight {
            if state.compositionIteration>=2 {
                configureSpotlightCaptions()
                for (i,caption) in spotlightCaptions.enumerated(){caption.isHidden=false;caption.position=CGPoint(x:c.x,y:anchored ? c.y+h*(i==0 ? 0.26:-0.25):h*(i==0 ? 0.73:0.22));caption.foregroundColor=bright.cgColor;caption.opacity=Float(i==0 ? 0.45:0.22)}
                let iris=rings[0];iris.isHidden=false;iris.path=CGPath(ellipseIn:CGRect(x:w*0.16,y:anchored ? c.y-h*0.15:h*0.32,width:w*0.68,height:h*0.30),transform:nil);iris.fillColor=state.primary.withAlphaComponent(state.lightBackground ? 0.025:0.035).cgColor;iris.strokeColor=bright.withAlphaComponent(0.15).cgColor;iris.lineWidth=u
                if state.compositionIteration>=3 {
                    let blades=CGMutablePath(),radius=min(w*0.35,h*0.24)
                    for i in 0..<8 {let a=Double(i)/8 * .pi*2+sin(time*0.18)*0.025*motion;blades.move(to:CGPoint(x:c.x+cos(a)*radius,y:c.y+sin(a)*radius));blades.addArc(center:c,radius:radius,startAngle:a,endAngle:a+0.24+unit(state.progress)*0.10,clockwise:false)}
                    rings[1].isHidden=false;rings[1].path=blades;rings[1].fillColor=nil;rings[1].strokeColor=bright.withAlphaComponent(0.45).cgColor;rings[1].lineWidth=3*u
                }
            }
            let width = min(w * 0.64, (nodes[state.activeIndex]?.width ?? 150) * 1.55 + 42 * u), y = c.y - 115 * u
            let start = CGPoint(x: c.x - width / 2, y: y), end = CGPoint(x: c.x + width / 2, y: y)
            let path = CGMutablePath(); path.move(to: start)
            path.addCurve(to: end, control1: CGPoint(x: start.x + width * 0.30, y: y - 4 * u),
                control2: CGPoint(x: end.x - width * 0.24, y: y + 6 * u))
            guide.isHidden = false; guide.path = path; guide.strokeColor = state.primary.cgColor; guide.lineWidth = 2.4 * u; guide.opacity = 0.9
            traveller.isHidden = false; traveller.path = sparkle(radius: 5 * u); traveller.position = CGPoint(x: c.x - width / 2 + width * unit(state.progress), y: y)
        }
        traveller.fillColor = bright.cgColor; traveller.shadowColor = state.primary.cgColor; traveller.shadowOpacity = 0.8; traveller.shadowRadius = 10 * u
    }
    private func selectedFont(size: CGFloat, bold: Bool) -> NSFont {
        let weight: NSFont.Weight = bold ? .bold : .medium
        switch state.fontName {
        case "SF Pro", "System", "SF Pro Display": return .systemFont(ofSize: size, weight: weight)
        case "SF Rounded", "New York":
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            return base.fontDescriptor.withDesign(state.fontName == "SF Rounded" ? .rounded : .serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        default: return LyricRenderQuality.installedFont(state.fontName, size: size) ?? .systemFont(ofSize: size, weight: weight)
        }
    }
    private func unit(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
    private func hash(_ value: Int) -> CGFloat {
        var n = UInt64(truncatingIfNeeded: value) &* 6364136223846793005 &+ 1442695040888963407
        n ^= n >> 29; n &*= 0x9e3779b97f4a7c15; n ^= n >> 32; return CGFloat(n & 0xffff) / 65535
    }
    private func sparkle(radius: CGFloat) -> CGPath {
        let p = CGMutablePath(); p.move(to: .init(x: 0, y: radius))
        p.addQuadCurve(to: .init(x: radius, y: 0), control: .init(x: radius * 0.13, y: radius * 0.13))
        p.addQuadCurve(to: .init(x: 0, y: -radius), control: .init(x: radius * 0.13, y: -radius * 0.13))
        p.addQuadCurve(to: .init(x: -radius, y: 0), control: .init(x: -radius * 0.13, y: -radius * 0.13))
        p.addQuadCurve(to: .init(x: 0, y: radius), control: .init(x: -radius * 0.13, y: radius * 0.13)); p.closeSubpath(); return p
    }
    /// Retain current vector/text presentation for a style dissolve without a
    /// synchronous full-display bitmap or any CoreText shaping on the input path.
    func presentationLayerSnapshot()->CALayer {
        Self.copyPresentation(state.style.usesEditorialScene ? editorial.root:scene)
    }
    static func copyPresentation(_ source:CALayer)->CALayer {
        let sample=source.presentation() ?? source
        let result:CALayer
        if let text=sample as? CATextLayer{
            let copy=CATextLayer();copy.string=text.string;copy.font=text.font;copy.fontSize=text.fontSize;copy.foregroundColor=text.foregroundColor;copy.alignmentMode=text.alignmentMode;copy.isWrapped=text.isWrapped;copy.truncationMode=text.truncationMode;copy.allowsFontSubpixelQuantization=text.allowsFontSubpixelQuantization;result=copy
        } else if let shape=sample as? CAShapeLayer{
            let copy=CAShapeLayer();copy.path=shape.path;copy.fillColor=shape.fillColor;copy.strokeColor=shape.strokeColor;copy.fillRule=shape.fillRule;copy.lineWidth=shape.lineWidth;copy.lineCap=shape.lineCap;copy.lineJoin=shape.lineJoin;copy.miterLimit=shape.miterLimit;copy.lineDashPattern=shape.lineDashPattern;copy.lineDashPhase=shape.lineDashPhase;copy.strokeStart=shape.strokeStart;copy.strokeEnd=shape.strokeEnd;result=copy
        } else{result=CALayer()}
        // init(layer:) is an animation-copy hook, not a public property clone:
        // standard AppKit layers otherwise lose frame/path/text at the handoff.
        result.bounds=sample.bounds;result.position=sample.position;result.anchorPoint=sample.anchorPoint;result.anchorPointZ=sample.anchorPointZ;result.zPosition=sample.zPosition;result.transform=sample.transform;result.sublayerTransform=sample.sublayerTransform;result.isGeometryFlipped=sample.isGeometryFlipped
        result.opacity=sample.opacity;result.isHidden=sample.isHidden;result.masksToBounds=sample.masksToBounds;result.contents=sample.contents;result.contentsRect=sample.contentsRect;result.contentsCenter=sample.contentsCenter;result.contentsGravity=sample.contentsGravity;result.contentsScale=sample.contentsScale;result.rasterizationScale=sample.rasterizationScale;result.minificationFilter=sample.minificationFilter;result.magnificationFilter=sample.magnificationFilter
        result.backgroundColor=sample.backgroundColor;result.borderColor=sample.borderColor;result.borderWidth=sample.borderWidth;result.cornerRadius=sample.cornerRadius;result.shadowColor=sample.shadowColor;result.shadowOffset=sample.shadowOffset;result.shadowRadius=sample.shadowRadius;result.shadowOpacity=sample.shadowOpacity;result.shadowPath=sample.shadowPath;result.allowsEdgeAntialiasing=sample.allowsEdgeAntialiasing;result.isOpaque=sample.isOpaque
        source.sublayers?.forEach{result.addSublayer(copyPresentation($0))}
        if let mask=source.mask{result.mask=copyPresentation(mask)}
        return result
    }
    func renderSnapshot(width: Int, height: Int, background: NSColor) -> CGImage? {
        if !state.style.usesEditorialScene { selectIndexes(); configureNodes() }
        render(delta: 0, settled: true, time: state.playbackTime.isFinite ? state.playbackTime : 0)
        return renderPresentationSnapshot(width: width, height: height, background: background)
    }
    /// Capture the composed frame without settling an in-flight page change.
    /// The reference path above deliberately remains deterministic.
    func renderPresentationSnapshot(width: Int, height: Int, background: NSColor = .clear) -> CGImage? {
        guard width > 0, height > 0, bounds.width > 0, bounds.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if state.style.usesEditorialScene { editorial.displayIfNeeded() }
        else { nodes.values.forEach { $0.text.displayIfNeeded() } }
        context.setFillColor(background.cgColor); context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: CGFloat(width) / bounds.width, y: CGFloat(height) / bounds.height)
        context.translateBy(x:sceneFrame.minX,y:sceneFrame.minY)
        (state.style.usesEditorialScene ? editorial.root : scene).render(in: context)
        return context.makeImage()
    }
}

/// Version1.13 original word-aware vector art. Paths are retained and bounded;
/// a source cue chooses an association, while the shared visible clock only
/// changes transforms, opacity and stroke reveal. Unknown words use handwriting.
@MainActor private final class LyricWordArtScene {
    let root=CALayer()
    private let pieces=(0..<9).map{_ in CAShapeLayer()}
    private let current=CAShapeLayer(),outgoing=CAShapeLayer(),ghost=CAShapeLayer(),context=CAShapeLayer()
    private var key="",cueKey="",contextKey="",category="abstract",association="abstract",previous="",cueAge=1.0,builds=0,retiringOpacity:Float=0
    private var paths:[String:CGPath]=[:],pathBuilds=0,pathHits=0
    private var semanticPosition=CGPoint.zero,semanticVelocity=CGPoint.zero
    private static let capeRed=NSColor(srgbRed:CGFloat(0xF0)/255,green:CGFloat(0x2C)/255,blue:CGFloat(0x3F)/255,alpha:1)
    private static let capeHighlight=NSColor(srgbRed:1,green:CGFloat(0x76)/255,blue:CGFloat(0x67)/255,alpha:1)
    private static let capeFill=capeRed.withAlphaComponent(0.80).cgColor
    private var lexicalKey="",neighborCategory="abstract",associationLookups=0
    func invalidateAssociations(){lexicalKey=""}
    var diagnostics:[String:Any]{["visible":!root.isHidden,"stageLayers":pieces.filter{!$0.isHidden}.count,
        "category":category,"association":association,"cueAge":cueAge,"geometryBuilds":builds,
        "pathBuilds":pathBuilds,"pathHits":pathHits,"cacheEntries":paths.count,
        "currentOpacity":current.opacity,"outgoingOpacity":outgoing.opacity,"x":current.position.x,"y":current.position.y,"associationLookups":associationLookups,
        "actorPositions":pieces.map{[$0.position.x,$0.position.y,$0.strokeEnd,$0.transform.m11,$0.transform.m12]}]}
    init(){
        for p in pieces+[ghost,outgoing,current,context]{p.fillColor=nil;p.lineCap = .round;p.lineJoin = .round;p.allowsEdgeAntialiasing=true;root.addSublayer(p)}
    }
    func update(_ state:LyricRenderState,bounds:CGRect,time:Double,delta:Double,settled:Bool,motion:Double,scale:CGFloat){
        let stage=state.wordArtRefinement,available=state.words.indices.contains(state.activeIndex)
        root.frame=bounds;root.isHidden = !available || state.isUntimed || ![.divideInk,.punkRocker,.sunflower].contains(state.style) || stage<2
        guard !root.isHidden else{return}
        let w=bounds.width,h=bounds.height,u=max(0.1,w/1600),t=motion>0 ? time:0
        let next="\(state.style)|\(bounds.size)"
        if key != next{key=next;build(state.style,bounds:bounds);builds+=1;cueKey="";contextKey="";lexicalKey="";semanticPosition = .zero;semanticVelocity = .zero}
        let word=state.words[state.activeIndex],lookup="\(state.activeIndex)|\(word.text)|\(word.lineID)"
        if lexicalKey != lookup{lexicalKey=lookup;let result=Self.association(state.words,index:state.activeIndex);category=result.category;association=result.source;neighborCategory=Self.contextAssociation(state.words,index:state.activeIndex,excluding:category);associationLookups+=1}
        let cue="\(state.style)|\(state.words[state.activeIndex].lineID)|\(category)"
        if cueKey != cue{
            previous=cueKey;cueKey=cue;cueAge=settled ? 1:0
            outgoing.path=current.path;outgoing.position=current.position;outgoing.transform=current.transform;retiringOpacity=current.opacity
            current.path=semanticPath(category,u:u);ghost.path=current.path
        }
        cueAge=settled ? 1:cueAge+delta
        let palette: [NSColor]
        if state.style == .punkRocker {palette=[NSColor(srgbRed:0.98,green:0.18,blue:0.18,alpha:1),NSColor(srgbRed:1,green:0.82,blue:0.16,alpha:1),NSColor(srgbRed:0.20,green:0.62,blue:1,alpha:1)]}
        else if state.style == .sunflower {palette=[NSColor(srgbRed:1,green:0.24,blue:0.39,alpha:1),NSColor(srgbRed:1,green:0.78,blue:0.19,alpha:1),NSColor(srgbRed:0.16,green:0.82,blue:0.95,alpha:1)]}
        else {palette=[state.highlight,state.primary.blended(withFraction:0.80,of:.white) ?? .white,state.secondary]}
        for(i,p)in pieces.enumerated(){
            p.isHidden=i>=stage-1;p.contentsScale=scale*1.8;p.rasterizationScale=scale
            let c=palette[i%3];p.strokeColor=(state.lightBackground ? (c.blended(withFraction:0.30,of:.black) ?? c):c).cgColor
            p.lineWidth=max(0.75,u*(state.style == .divideInk ? 1.5:1.8));p.opacity=Float(i==0 ? 0.72:0.50)
            p.fillColor=nil;p.transform=CATransform3DIdentity;p.position = .zero;p.strokeEnd=1
        }
        // Long strokes and living objects remain outside the measured lyric
        // phrase band, preserving room for multiple readable source words.
        if state.style == .punkRocker{
            pieces[0].fillColor=palette[0].withAlphaComponent(0.12).cgColor
            // Scarlet cloth matches the Mac Beats Superman theme; cape paths,
            // motion and lyric typography keep their accepted originals. The
            // matte fill remains scarlet over blue as well as dark canvases.
            if stage>=3{pieces[1].strokeColor=Self.capeRed.cgColor;pieces[1].fillColor=Self.capeFill;pieces[1].position=CGPoint(x:sin(t*0.7)*8*u*motion,y:sin(t*0.5)*3*u*motion)}
            if stage>=4{pieces[2].strokeEnd=CGFloat(0.65+0.35*sin(t*0.65));pieces[2].position=CGPoint(x:sin(t*0.4)*12*u*motion,y:0)}
            if stage>=5{pieces[3].opacity=Float(0.22+sin(unit(state.progress) * .pi)*0.22)}
            if stage>=7{pieces[5].strokeColor=Self.capeHighlight.cgColor;pieces[5].position=CGPoint(x:0,y:sin(t*0.9)*7*u*motion)}
            if stage>=8{pieces[6].strokeEnd=CGFloat(0.45+(sin(t*0.6)+1)*0.275)}
            if stage>=9{pieces[7].opacity=Float(0.45+sin(unit(state.progress) * .pi)*0.35)}
            if stage>=10{pieces[8].fillColor=palette[1].withAlphaComponent(0.16).cgColor;pieces[8].lineWidth=max(0.5,u)}
        }else if state.style == .sunflower{
            pieces[0].fillColor=palette[2].withAlphaComponent(0.035).cgColor
            if stage>=3{pieces[1].fillColor=NSColor(white:0.02,alpha:0.60).cgColor;pieces[1].strokeColor=palette[0].cgColor;pieces[1].position=CGPoint(x:0,y:sin(t*0.75)*4*u*motion)}
            if stage>=4{pieces[2].strokeEnd=CGFloat(0.62+(sin(t*0.6)+1)*0.19)}
            if stage>=5{pieces[3].position=CGPoint(x:sin(t*0.7)*10*u*motion,y:abs(sin(t*0.7))*7*u*motion)}
            if stage>=6{pieces[4].position=CGPoint(x:sin(t*0.35)*10*u*motion,y:0)}
            if stage>=7{rotate(pieces[5],angle:t*0.06*motion,center:CGPoint(x:w*0.85,y:h*0.20))}
            if stage>=8{pieces[6].position=CGPoint(x:sin(t*0.24)*18*u*motion,y:0);pieces[6].opacity=0.25}
            if stage>=9{pieces[7].strokeEnd=CGFloat(0.32+unit(state.progress)*0.68);pieces[7].opacity=0.72}
            if stage>=10{pieces[8].fillColor=palette[0].withAlphaComponent(0.14).cgColor;pieces[8].strokeColor=nil}
        }else{
            // Cumulative Divide passes: selected paint / semantic sketch /
            // traced ink / dry fibers / neighboring meaning / living contour /
            // outgoing carryover / pigment grain / readable final composition.
            pieces[0].isHidden=true;pieces[1].isHidden=true;pieces[2].isHidden=true;pieces[3].isHidden=true
            if stage>=6{pieces[4].opacity=0.26}
            if stage>=7{pieces[5].strokeEnd=CGFloat(0.45+(sin(t*0.55)+1)*0.275);pieces[5].opacity=0.43}
            if stage>=8{pieces[6].opacity=0.23}
            if stage>=9{pieces[7].fillColor=state.highlight.withAlphaComponent(0.34).cgColor;pieces[7].strokeColor=nil}
            if stage>=10{pieces[8].opacity=0.48;pieces[8].strokeColor=palette[1].cgColor}
        }
        let semanticVisible=state.style == .divideInk && stage>=3
        [current,outgoing,ghost,context].forEach{$0.isHidden = !semanticVisible;$0.contentsScale=scale*1.8;$0.strokeColor=(state.style == .divideInk ? palette[1]:palette[1]).cgColor;$0.lineWidth=max(1.0,u*(stage>=10 ? 2.0:1.7));$0.fillColor=nil}
        guard semanticVisible else{return}
        let line=state.words[state.activeIndex].lineID
        let target=CGPoint(x:w*(state.style == .divideInk ? (line%2==0 ? 0.23:0.78):0.84),y:h*(state.style == .divideInk ? 0.78:0.80))
        if settled || semanticPosition == .zero{semanticPosition=target;semanticVelocity = .zero}
        else{let alpha=1-exp(-delta*8);semanticPosition.x+=(target.x-semanticPosition.x)*alpha;semanticPosition.y+=(target.y-semanticPosition.y)*alpha}
        current.position=CGPoint(x:semanticPosition.x+(stage>=7 ? sin(t*0.64)*4*u*motion:0),y:semanticPosition.y+(stage>=7 ? cos(t*0.7)*4*u*motion:0))
        let angle=stage>=7 ? sin(t*0.45)*0.035*motion:0
        current.transform=CATransform3DMakeRotation(angle,0,0,1)
        let fade=unit(cueAge/(stage>=8 ? 0.24:0.16)),smooth=fade*fade*(3-2*fade)
        current.opacity=Float(0.88*smooth)
        current.strokeEnd=CGFloat(stage>=4 ? min(1,0.16+cueAge*3):1)
        outgoing.opacity=stage>=8 && !previous.isEmpty ? retiringOpacity*Float(1-smooth):0
        ghost.isHidden=stage<8;ghost.position=CGPoint(x:current.position.x+2.4*u,y:current.position.y-1.8*u);ghost.transform=current.transform;ghost.opacity=current.opacity*0.15;ghost.strokeEnd=current.strokeEnd;ghost.lineWidth=max(0.55,u)
        let other=neighborCategory
        let ckey="\(other)|\(u)";if contextKey != ckey{contextKey=ckey;context.path=semanticPath(other,u:u)}
        context.isHidden=stage<6;context.position=CGPoint(x:w*0.78,y:h*0.20);context.transform=CATransform3DMakeScale(0.61,0.61,1);context.opacity=0.39;context.strokeEnd=CGFloat(stage>=7 ? 0.72+(sin(t*0.5)+1)*0.14:1)
    }
    private func rotate(_ p:CALayer,angle:Double,center:CGPoint){var t=CATransform3DMakeTranslation(center.x,center.y,0);t=CATransform3DRotate(t,angle,0,0,1);p.transform=CATransform3DTranslate(t,-center.x,-center.y,0)}
    private static let lexicon:[(String,[String])]=[
        ("heart",["love","heart","darling","baby","kiss","feeling","feelings","愛","恋","心","प्यार","दिल"]),
        ("home",["home","house","castle","hill","town","village","家","城","故郷","घर"]),
        ("journey",["road","street","drive","run","running","ride","way","journey","道","走","旅","राह","सफर"]),
        ("sky",["sky","star","stars","moon","night","dream","dreams","空","星","月","夢","आसमान","तारा"]),
        ("fire",["fire","flame","burn","burning","light","lights","shine","sun","炎","火","光","太陽","आग","रोशनी"]),
        ("music",["music","song","sing","singing","dance","dancing","beat","melody","歌","踊","音","नाच","गाना"]),
        ("time",["time","clock","year","years","memory","memories","remember","yesterday","時間","時","昨日","思い出","याद","समय"]),
        ("water",["water","rain","river","sea","ocean","tears","cry","wave","波","水","雨","海","涙","बारिश","पानी"]),
        ("flight",["fly","flying","free","freedom","bird","wings","away","wind","翼","飛","風","自由","उड़","हवा"]),
        ("flower",["flower","flowers","sunflower","grow","growing","garden","bloom","花","咲","फूल"])]
    nonisolated private static func normalized(_ text:String)->String{text.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"en_US_POSIX")).lowercased().filter{$0.isLetter || $0.isNumber}}
    private static var lexicalCache:[String:String]=[:]
    private static let normalizedLexicon=lexicon.map{category,terms in(category,terms.map(normalized))}
    private static func direct(_ text:String)->String?{
        if let cached=lexicalCache[text]{return cached.isEmpty ? nil:cached}
        let value=normalized(text);guard !value.isEmpty else{return nil}
        for(category,terms)in normalizedLexicon{for term in terms{if value==term || !term.unicodeScalars.allSatisfy({$0.isASCII}) && value.contains(term){if lexicalCache.count>=512{lexicalCache.removeAll(keepingCapacity:true)};lexicalCache[text]=category;return category}}}
        if lexicalCache.count>=512{lexicalCache.removeAll(keepingCapacity:true)};lexicalCache[text]="";return nil
    }
    private static func association(_ words:[RenderedWord],index:Int)->(category:String,source:String){
        guard words.indices.contains(index) else{return("abstract","abstract")}
        if let c=direct(words[index].text){return(c,"word")}
        for distance in 1...8{for n in [index-distance,index+distance] where words.indices.contains(n) && words[n].lineID==words[index].lineID{if let c=direct(words[n].text){return(c,"line context")}}}
        return("abstract","handwriting")
    }
    private static func contextAssociation(_ words:[RenderedWord],index:Int,excluding:String)->String{
        for distance in 1...8{for n in [index+distance,index-distance] where words.indices.contains(n) && words[n].lineID==words[index].lineID{if let c=direct(words[n].text),c != excluding{return c}}};return "abstract"
    }
    private func unit(_ v:Double)->Double{v.isFinite ? min(1,max(0,v)):0}
    private func semanticPath(_ category:String,u:CGFloat)->CGPath{
        let key="\(category)|\(u)";if let path=paths[key]{pathHits+=1;return path}
        let p=CGMutablePath()
        func point(_ x:Double,_ y:Double)->CGPoint{CGPoint(x:x*u,y:y*u)}
        func line(_ x:Double,_ y:Double,_ xx:Double,_ yy:Double){p.move(to:point(x,y));p.addLine(to:point(xx,yy))}
        func circle(_ x:Double,_ y:Double,_ r:Double){p.addEllipse(in:CGRect(x:(x-r)*u,y:(y-r)*u,width:r*2*u,height:r*2*u))}
        switch category{
        case "heart":p.move(to:point(0,-43));p.addCurve(to:point(-4,30),control1:point(-96,16),control2:point(-32,75));p.addCurve(to:point(0,-43),control1:point(38,82),control2:point(88,22));line(-45,48,-53,58);line(43,49,53,60)
        case "home":
            for x in [-48.0,28]{p.addRect(CGRect(x:x*u,y:-40*u,width:20*u,height:70*u));for j in 0..<3{p.addRect(CGRect(x:(x+Double(j)*8-2)*u,y:29*u,width:5*u,height:13*u))}}
            line(-28,10,28,10);line(-48,-40,49,-40);p.move(to:point(-13,-40));p.addLine(to:point(-13,-12));p.addQuadCurve(to:point(12,-12),control:point(0,8));p.addLine(to:point(12,-40));line(30,49,30,66);line(30,66,47,61);line(47,61,30,56)
        case "journey":
            for side in [-1.0,1]{p.move(to:point(side*62,-38));p.addCurve(to:point(side*18,46),control1:point(side*15,-5),control2:point(side*45,21))};for j in 0..<6{let y=Double(j)*13-35;line(-3,y,0,y+7)};line(41,21,58,38);line(58,38,43,36);line(58,38,56,23)
        case "sky":
            for j in 0..<10{let a=Double(j)/10 * .pi*2,r=Double(j%2==0 ? 46:19),q=point(cos(a)*r,sin(a)*r);if j==0{p.move(to:q)}else{p.addLine(to:q)}};p.closeSubpath();circle(-58,34,3);circle(56,-26,2);line(-52,-24,-44,-24);line(-48,-28,-48,-20)
        case "fire":
            p.move(to:point(-30,-30));p.addCurve(to:point(0,55),control1:point(-57,7),control2:point(1,20));p.addQuadCurve(to:point(25,8),control:point(-2,19));p.addQuadCurve(to:point(33,30),control:point(43,23));p.addCurve(to:point(-30,-30),control1:point(63,-27),control2:point(-4,-64));p.move(to:point(-6,-28));p.addQuadCurve(to:point(8,14),control:point(-24,-8));p.addQuadCurve(to:point(-6,-28),control:point(34,-27));line(-51,15,-60,24);line(48,44,56,56)
        case "music":
            line(-22,-24,-22,43);line(-22,43,28,53);line(28,53,28,-13);line(-22,31,28,41);p.addEllipse(in:CGRect(x:-49*u,y:-43*u,width:27*u,height:17*u));p.addEllipse(in:CGRect(x:1*u,y:-32*u,width:27*u,height:17*u));for j in 0..<3{let x=Double(j)*12+47;line(x,-13,x,Double(j%2==0 ? 20:5))}
        case "time":circle(0,0,43);circle(0,0,47);line(0,0,-4,28);line(0,0,25,-13);for j in 0..<12{let a=Double(j)/12 * .pi*2;line(cos(a)*36,sin(a)*36,cos(a)*40,sin(a)*40)};line(-44,47,-57,47);line(-57,47,-57,34)
        case "water":
            for row in 0..<3{let y=Double(row)*18-30;p.move(to:point(-64,y));for j in 0..<4{let x=Double(j)*32-64;p.addCurve(to:point(x+32,y),control1:point(x+8,y+17),control2:point(x+24,y-17))}};p.move(to:point(-8,29));p.addQuadCurve(to:point(4,53),control:point(-5,42));p.addQuadCurve(to:point(-8,29),control:point(20,20))
        case "flight":p.move(to:point(-62,-7));p.addCurve(to:point(0,-14),control1:point(-45,48),control2:point(-15,30));p.addCurve(to:point(65,23),control1:point(24,41),control2:point(48,44));p.move(to:point(-12,-20));p.addQuadCurve(to:point(-42,-35),control:point(-23,-41));line(-61,-23,-76,-28);line(-54,-34,-66,-39)
        case "flower":
            circle(0,15,12);for j in 0..<9{let a=Double(j)/9 * .pi*2;p.addEllipse(in:CGRect(x:(cos(a)*28-11)*u,y:(sin(a)*28+4)*u,width:22*u,height:22*u))};p.move(to:point(0,2));p.addQuadCurve(to:point(-10,-54),control:point(11,-28));p.move(to:point(-5,-27));p.addQuadCurve(to:point(-36,-20),control:point(-33,-3));p.addQuadCurve(to:point(-5,-27),control:point(-30,-44))
        default:
            p.move(to:point(-50,-15));p.addCurve(to:point(42,13),control1:point(-5,58),control2:point(63,-46));p.addCurve(to:point(-30,18),control1:point(26,58),control2:point(-55,-34));line(34,-30,57,-12);line(57,-12,41,-14);line(57,-12,54,-27)
        }
        if paths.count>=128{paths.removeAll(keepingCapacity:true)};paths[key]=p;pathBuilds+=1;return p
    }
    private func build(_ style:LyricVisualStyle,bounds:CGRect){
        let w=bounds.width,h=bounds.height,u=max(0.1,w/1600),p=(0..<9).map{_ in CGMutablePath()}
        func point(_ x:Double,_ y:Double)->CGPoint{CGPoint(x:x*w,y:y*h)}
        func line(_ i:Int,_ x:Double,_ y:Double,_ xx:Double,_ yy:Double){p[i].move(to:point(x,y));p[i].addLine(to:point(xx,yy))}
        func polygon(_ i:Int,_ points:[(Double,Double)]){for(j,v)in points.enumerated(){if j==0{p[i].move(to:point(v.0,v.1))}else{p[i].addLine(to:point(v.0,v.1))}};p[i].closeSubpath()}
        func ring(_ i:Int,_ x:Double,_ y:Double,_ r:Double){p[i].addEllipse(in:CGRect(x:x*w-r*u,y:y*h-r*u,width:r*2*u,height:r*2*u))}
        if style == .punkRocker{
            // An original offset diamond crest and hand-cut lightning ribbon;
            // no character likeness or film-logo asset is copied.
            polygon(0,[(0.44,0.86),(0.47,0.92),(0.56,0.91),(0.59,0.85),(0.51,0.76)])
            p[0].move(to:point(0.55,0.883));p[0].addCurve(to:point(0.485,0.862),control1:point(0.49,0.914),control2:point(0.451,0.873));p[0].addCurve(to:point(0.535,0.831),control1:point(0.522,0.851),control2:point(0.565,0.852));p[0].addCurve(to:point(0.49,0.814),control1:point(0.515,0.805),control2:point(0.49,0.818));line(0,0.482,0.885,0.535,0.884);line(0,0.493,0.841,0.542,0.839)
            p[1].move(to:point(0.18,0.84));p[1].addCurve(to:point(0.28,0.14),control1:point(0.03,0.69),control2:point(0.32,0.42));p[1].addCurve(to:point(0.10,0.22),control1:point(0.23,0.22),control2:point(0.14,0.29));p[1].addCurve(to:point(0.18,0.84),control1:point(0.03,0.48),control2:point(0.07,0.76));p[1].closeSubpath()
            for j in 0..<3{p[2].move(to:point(0.12,0.86-Double(j)*0.025));p[2].addCurve(to:point(0.86,0.76-Double(j)*0.025),control1:point(0.34,1.02-Double(j)*0.025),control2:point(0.65,0.96-Double(j)*0.025))}
            for j in 0..<13{let a=Double(j)/13 * .pi*2;line(3,0.51+cos(a)*0.085,0.85+sin(a)*0.13,0.51+cos(a)*0.115,0.85+sin(a)*0.18)}
            for side in [0.11,0.89]{for j in 0..<5{line(4,side+Double(j)*0.01,0.29,side+Double(j)*0.017,0.34)}}
            for j in 0..<4{p[5].move(to:point(0.115+Double(j)*0.019,0.70));p[5].addCurve(to:point(0.21+Double(j)*0.016,0.21),control1:point(0.12+Double(j)*0.015,0.48),control2:point(0.27+Double(j)*0.015,0.34))}
            p[6].move(to:point(0.10,0.14));p[6].addCurve(to:point(0.91,0.16),control1:point(0.33,0.07),control2:point(0.63,0.25));line(6,0.10,0.12,0.31,0.13)
            for j in 0..<7{line(7,0.415+Double(j)*0.028,0.75,0.42+Double(j)*0.028,0.73)}
            for j in 0..<28{let x=0.32+Double(j)*0.014;ring(8,x,0.11+sin(Double(j)*4.3)*0.008,0.8+Double(j%3)*0.4)}
        }else if style == .sunflower{
            for j in 0..<12{let x=0.12+Double(j)*0.064,height=0.06+abs(sin(Double(j)*2.9))*0.10;p[0].addRect(CGRect(x:x*w,y:h*0.08,width:w*0.044,height:h*height));for row in 0..<3{line(0,x+0.01,0.10+Double(row)*0.023,x+0.033,0.10+Double(row)*0.023)}}
            p[1].move(to:point(0.77,0.85));p[1].addCurve(to:point(0.82,0.96),control1:point(0.72,0.93),control2:point(0.77,0.96));p[1].addCurve(to:point(0.87,0.85),control1:point(0.87,0.98),control2:point(0.91,0.91));polygon(1,[(0.77,0.85),(0.735,0.81),(0.75,0.75),(0.77,0.78),(0.765,0.68),(0.875,0.68),(0.87,0.78),(0.895,0.75),(0.91,0.81),(0.87,0.85)]);line(1,0.82,0.83,0.82,0.69);line(1,0.785,0.73,0.85,0.73);line(1,0.79,0.85,0.79,0.79);line(1,0.85,0.85,0.85,0.79)
            polygon(1,[(0.784,0.903),(0.813,0.883),(0.807,0.868),(0.787,0.879)]);polygon(1,[(0.857,0.903),(0.828,0.883),(0.834,0.868),(0.854,0.879)])
            ring(1,0.82,0.765,6);for side in [-1.0,1]{for j in 0..<3{let y=0.76+Double(j)*0.006;line(1,0.82+side*0.004,y,0.82+side*0.018,y+Double(j-1)*0.009)}}
            for j in 0..<5{line(2,0.08,0.94,0.08+Double(j)*0.04,0.73)};for j in 1...4{let v=Double(j)*0.04;p[2].move(to:point(0.08+v,0.94));p[2].addQuadCurve(to:point(0.08,0.94-v*1.8),control:point(0.08+v*0.17,0.94-v*0.2))}
            polygon(3,[(0.15,0.29),(0.16,0.37),(0.20,0.35),(0.22,0.30),(0.27,0.28),(0.28,0.25),(0.15,0.25)]);line(3,0.15,0.26,0.275,0.26);for j in 0..<4{line(3,0.175+Double(j)*0.01,0.31,0.192+Double(j)*0.01,0.325)};line(3,0.145,0.24,0.29,0.24)
            p[4].addRoundedRect(in:CGRect(x:w*0.10,y:h*0.75,width:w*0.17,height:h*0.07),cornerWidth:9*u,cornerHeight:9*u);for j in 0..<4{p[4].addRect(CGRect(x:w*(0.115+Double(j)*0.035),y:h*0.77,width:w*0.025,height:h*0.028))};ring(4,0.13,0.745,6);ring(4,0.24,0.745,6);line(4,0.09,0.735,0.29,0.735)
            ring(5,0.85,0.20,13);for j in 0..<10{let a=Double(j)/10 * .pi*2;ring(5,0.85+cos(a)*0.019,0.20+sin(a)*0.030,8)}
            for j in 0..<10{let x=0.18+Double(j)*0.07,height=0.025+abs(sin(Double(j)*2.5))*0.05;p[6].addRect(CGRect(x:x*w,y:h*0.06,width:w*0.05,height:h*height))}
            p[7].move(to:point(0.87,0.91));p[7].addCurve(to:point(0.72,0.23),control1:point(0.99,0.71),control2:point(0.65,0.44));ring(7,0.72,0.23,7)
            for j in 0..<58{let x=0.09+Double(j%10)*0.009,y=0.61+Double(j/10)*0.016;ring(8,x,y,1.2+Double(j%3)*0.25)}
        }else{
            p[4].move(to:point(0.71,0.18));p[4].addQuadCurve(to:point(0.87,0.20),control:point(0.82,0.13));line(4,0.87,0.20,0.85,0.18);line(4,0.87,0.20,0.84,0.21)
            p[5].move(to:point(0.14,0.80));p[5].addCurve(to:point(0.33,0.78),control1:point(0.10,0.98),control2:point(0.41,0.93));p[5].addCurve(to:point(0.13,0.79),control1:point(0.29,0.65),control2:point(0.18,0.68))
            for j in 0..<3{line(6,0.67+Double(j)*0.014,0.17,0.70+Double(j)*0.014,0.185)}
            for j in 0..<44{let x=0.12+Double(j%16)*0.048,y=j<16 ? 0.88:0.11+sin(Double(j)*3.1)*0.015;ring(7,x,y,0.8+Double(j%3)*0.7)}
            line(8,0.12,0.755,0.16,0.73);line(8,0.15,0.735,0.16,0.73);line(8,0.16,0.73,0.157,0.75);for j in 0..<4{line(8,0.85+Double(j)*0.008,0.82,0.86+Double(j)*0.008,0.84)}
        }
        for(i,path)in p.enumerated(){pieces[i].path=path}
    }
}

/// Seven original typographic treatments share a cached native-layer clock,
/// but use different compositions, glyph materials and decorative geometry.
@MainActor
private final class EditorialLyricScene {
    private final class Letter {
        let root = CALayer(), paper = CAShapeLayer(), grain = CAShapeLayer(), text = CATextLayer()
        var advance: CGFloat = 0, heightFactor: CGFloat = 1
        var textInk = CGRect.null
        init() {
            root.addSublayer(paper); root.addSublayer(grain); root.addSublayer(text)
            paper.lineJoin = .round; paper.allowsEdgeAntialiasing = true
            text.alignmentMode = .center; text.isWrapped = false
            text.minificationFilter = .trilinear; text.magnificationFilter = .linear
        }
    }
    private final class Word {
        let root = CALayer(), paper = CAShapeLayer(), text = CATextLayer(), fill = CATextLayer()
        let outline=CAShapeLayer(),glow=CAShapeLayer(),echo=CAShapeLayer(),charge=CAShapeLayer(),chargeMask=CALayer(),fillMask=CALayer(),paintMask=CAShapeLayer()
        var letters: [Letter] = []
        var width: CGFloat = 0, size: CGFloat = 0, height: CGFloat = 0
        var textInk = CGRect.null, outlineInk = CGRect.null
        var focus = 0.0, rowFocus = 0.0, wordFill = 0.0, cueProgress = 0.0, presence = 0.0, cueEmphasis = 0.0, visualAlpha = 0.0, position = CGPoint.zero, velocity = CGPoint.zero
        var configured = ""
        init() {
            root.opacity = 0
            root.addSublayer(paper); root.addSublayer(echo); root.addSublayer(glow); root.addSublayer(outline)
            root.addSublayer(charge);charge.mask=chargeMask;chargeMask.backgroundColor=NSColor.white.cgColor
            root.addSublayer(text);root.addSublayer(fill);fill.mask=fillMask
            fillMask.backgroundColor = NSColor.white.cgColor
            for item in [paper, outline, glow, echo] { item.lineJoin = .round; item.lineCap = .round; item.allowsEdgeAntialiasing = true }
            for item in [text, fill] {
                item.alignmentMode = .center; item.isWrapped = false; item.truncationMode = .none
                item.minificationFilter = .trilinear; item.magnificationFilter = .linear
            }
        }
    }
    private final class Brush {
        let root = CALayer(), base = CAShapeLayer(), paint = CAShapeLayer(), revealMask = CAShapeLayer()
        let offset = CAShapeLayer(), border = CAShapeLayer(), dots = CAShapeLayer()
        var width: CGFloat = 0, height: CGFloat = 0, reveal = 0.0, version = 0
        init() {
            root.addSublayer(offset); root.addSublayer(base); root.addSublayer(paint); root.addSublayer(border); root.addSublayer(dots)
            paint.mask = revealMask
            revealMask.fillColor = NSColor.white.cgColor; revealMask.strokeColor = nil
            [base, paint, offset, border, dots].forEach { $0.lineJoin = .round; $0.allowsEdgeAntialiasing = true }
        }
    }
    let root = CALayer()
    private let typography=CALayer(),ornament=CALayer(),legacyArtwork=CALayer(),brushPresentation=CALayer()
    private let stagecraft=LyricStagecraftScene()
    private let encore=LyricEncoreScene()
    private let wordArt=LyricWordArtScene()
    private let stroke = CAShapeLayer(), accent = CAShapeLayer(), detail = CAShapeLayer()
    private var nodes: [Int: Word] = [:], brushes: [Int: Brush] = [:]
    private var blueHero:Word?,blueOutgoing:Word?,blueHeroIndex = -1,blueOutgoingIndex = -1
    private var blueHeroAge=1.0,blueContextAge=1.0,blueContextKey=""
    private var blueSatellites:[Int:Word]=[:]
    private let blueAccent=BlueLockTypeAccent()
    private var blueDecorKey="",blueDecorAssigned=false,blueDecorBuilds=0
    private var bluePitch:CGPath?,blueScore:CGPath?,blueProgress:CGPath?

    private var rows: [[Int]] = [], rowOf: [Int: Int] = [:], selected = Set<Int>()
    private var untimedHeights: [CGFloat] = []
    private struct RowMetricContext: Equatable {
        var font: NSFont
        var style: LyricVisualStyle
        var tracking: CGFloat
        var locale: String
        var designIteration: Int
        var styleRefinement: Int
    }
    // Keep only the current timeline's exact advances. A moving viewport still
    // repacks rows at its current width without reshaping every song word.
    private var rowMetricContext: RowMetricContext?
    private var rowMetricWidths: [CGFloat] = []
    private var rowMetricWordsMeasured = 0, rowMetricCacheHits = 0, rowLayoutPasses = 0
    func updatePlaybackSample(_ next: LyricRenderState) {
        state.progress = next.progress; state.playbackTime = next.playbackTime
        state.energy = next.energy; state.bass = next.bass; state.beat = next.beat
        // This is already sampled from the exact monotonic anchor. Do not add
        // the older source-update slope a second time after a midword change.
        progressReceipt = ProcessInfo.processInfo.systemUptime; progressRate = 0
    }
    var focusReference: LyricFocusReference?
    private func focusY(_ fraction: CGFloat) -> CGFloat {
        guard state.hasTypographyReference, let focusReference else { return bounds.height * fraction }
        return focusReference.localY(fraction, in: focusReferenceViewport, clearance: nominalSize * 0.85)
    }
    var focusViewport: CGRect?
    private var focusReferenceViewport: CGRect { focusViewport ?? bounds }
    private var state = LyricRenderState(words: [], activeIndex: -1, style: .simple)
    private var bounds = CGRect.zero, displayScale: CGFloat = 1
    private var activeRow = 0, rowPosition = 0.0, scrollIndex = 0.0
    // Naruto phrases share one vertical motion state. Cue emphasis never
    // repacks neighboring letters or feeds another position spring.
    private var narutoRowPosition = 0.0, narutoRowVelocity = 0.0
    private var restMix = 0.0, restLineIndexes: [Int] = []
    private var energy = 0.0, beat = 0.0, presence = 0.0
    private var progressRate = 0.0, progressReceipt = 0.0
    private var glyphConfigurations = 0
    private var glyphPaths:[String:CGPath]=[:],glyphPathBuilds=0,glyphPathHits=0
    private struct NarutoInk {
        let primaryProbe: CGColor, highlightProbe: CGColor
        let lightBackground: Bool
        let white: NSColor, color: NSColor, tint: NSColor
        let whiteCG: CGColor, restingFillCG: CGColor, glowCG: CGColor, echoCG: CGColor
    }
    private var narutoInk: NarutoInk?
    private var narutoPaletteBuilds = 0, narutoOriginalGlyphBuilds = 0, originalFillGlyphBuilds = 0
    private func resolvedNarutoInk() -> NarutoInk {
        let primaryProbe = state.primary.cgColor, highlightProbe = state.highlight.cgColor
        if let ink = narutoInk, ink.primaryProbe == primaryProbe, ink.highlightProbe == highlightProbe, ink.lightBackground == state.lightBackground { return ink }
        let white = state.lightBackground ? state.primary : (state.primary.blended(withFraction: 0.91, of: .white) ?? .white)
        let color = state.lightBackground ? (state.highlight.blended(withFraction: 0.22, of: .black) ?? state.primary) : (state.highlight.blended(withFraction: 0.26, of: .white) ?? .white)
        let tint = state.lightBackground ? color : (state.highlight.blended(withFraction: 0.20, of: .white) ?? white)
        let ink = NarutoInk(primaryProbe: primaryProbe, highlightProbe: highlightProbe, lightBackground: state.lightBackground,
            white: white, color: color, tint: tint, whiteCG: white.cgColor,
            restingFillCG: (white.blended(withFraction: 0, of: tint) ?? white).cgColor,
            glowCG: tint.withAlphaComponent(0.6).cgColor, echoCG: state.primary.withAlphaComponent(0.45).cgColor)
        narutoInk = ink; narutoPaletteBuilds += 1
        return ink
    }
    private var lastPunkCueReceipt = 0.0, rapidPunkPressure = 0.0, rapidPunkTarget = 0.0
    var retainedNodeCount: Int { nodes.count }
    var sceneDiagnostics: [String: Any] {
        ["selectedIndexes": selected.sorted(), "retainedNodes": nodes.count,
         "retainedLetters": nodes.values.reduce(0) { $0 + $1.letters.count }, "logicalRows": rows.count,
          "retainedBrushes": brushes.count, "glyphConfigurations": glyphConfigurations,
          "rowMetricWordsMeasured": rowMetricWordsMeasured, "rowMetricCacheHits": rowMetricCacheHits,
          "retainedRowMetricCount": rowMetricWidths.count, "rowLayoutPasses": rowLayoutPasses,
         "sourceProgress":state.progress,"rootOpacity":root.opacity,"isLyricRest":state.isLyricRest,"hasActiveCue":state.hasActiveCue,"hasPresentedCue":state.hasPresentedCue,"isCueEndHold":state.isCueEndHold,"restMix":restMix,"restSentenceIndexes":restLineIndexes,"activeEmphasisMax":nodes.values.map(\.focus).max() ?? 0,"wordFillMax":nodes.values.map(\.wordFill).max() ?? 0,"presentedWordFill":nodes[state.activeIndex]?.wordFill ?? 0,"progressRate":progressRate,
         "styleRefinement": state.styleRefinement,"compositionIteration":state.compositionIteration, "focusedWordSize": nodes[state.activeIndex]?.size ?? 0,
         "rapidCuePressure":rapidPunkPressure,"glyphPathBuilds":glyphPathBuilds,"glyphPathHits":glyphPathHits,"narutoPaletteBuilds":narutoPaletteBuilds,"narutoOriginalGlyphBuilds":narutoOriginalGlyphBuilds,"originalFillGlyphBuilds":originalFillGlyphBuilds,"stagecraftLayers":stagecraft.visibleCount,"stagecraft":stagecraft.diagnostics,"sceneRefinement":state.sceneRefinement,"encore":encore.diagnostics,"wordArt":wordArt.diagnostics,
         "blueHeroSlots":blueHeroDiagnostics,"blueLockDesign":state.blueLockDesign.rawValue,
         "blueGlyphPasses":state.style == .blueLock ? 1:0,"blueAccent":blueAccent.diagnostics,"blueDecorBuilds":blueDecorBuilds,
         "blueSatellites":blueSatellites.keys.sorted().map{index -> [String:Any] in let node=blueSatellites[index]!;return ["index":index,"opacity":node.root.opacity,"x":node.position.x,"y":node.position.y,"boundsWidth":node.root.bounds.width,"boundsHeight":node.root.bounds.height]},

         "wordLayers": nodes.keys.sorted().map { index -> [String:Any] in
             let node=nodes[index]!, box=paperBounds(node)
             return ["index":index,"current":state.hasPresentedCue && index==state.activeIndex,"z":node.root.zPosition,
                "ink":node.outline.fillColor?.components?.map{String(format:"%.3f",Double($0))}.joined(separator:",") ?? "none",
                "opacity":node.root.opacity,"scale":hypot(node.root.transform.m11,node.root.transform.m12),
                "x":box.minX,"y":box.minY,"width":box.width,"height":box.height,
                "paintHeight":node.paper.path?.boundingBoxOfPath.height ?? 0,"paintWidth":node.paper.path?.boundingBoxOfPath.width ?? 0,
                "paintOpacity":node.paper.opacity,"paintFill":node.paper.fillColor?.components ?? [],"paintStroke":node.paper.strokeColor?.components ?? [],
                "letterInk":node.letters.first?.text.foregroundColor?.components ?? []]
         }]
    }
    private func paperBounds(_ node: Word) -> CGRect {
        var box=CGRect.null
        for letter in node.letters {
            guard let path=letter.paper.path else {continue}
            box=box.union(letter.paper.convert(path.boundingBoxOfPath,to:typography))
        }
        if box.isNull,let path=node.outline.path {box=node.outline.convert(path.boundingBoxOfPath,to:typography)}
        return box.isNull ? CGRect(origin:node.position,size:.zero) : box
    }
    var nodePresentation: [Int: (position: CGPoint, visibility: Double)] {
        var result=nodes.mapValues { ($0.position, $0.presence) }
        if hasFixedHero {
            if let hero=blueHero{result[blueHeroIndex]=(hero.position,Double(hero.root.opacity))}
            if let outgoing=blueOutgoing{result[blueOutgoingIndex]=(outgoing.position,Double(outgoing.root.opacity))}
        }
        return result
    }
    var artTextExclusionRects: [CGRect] {
        if state.style == .blueLock && hasFixedHero {return blueArtExclusionRects}
        return (Array(nodes.values)+[blueHero,blueOutgoing].compactMap{$0}).compactMap { node in
            guard node.root.opacity > 0.005 else {return nil}
            var box=paperBounds(node)
            for layer in [node.text,node.fill] where !layer.isHidden && layer.opacity > 0.005 {
                let rect=layer.convert(layer.bounds,to:typography);box=box.isEmpty ? rect:box.union(rect)
            }
            for letter in node.letters where !letter.root.isHidden {
                let rect=letter.text.convert(letter.text.bounds,to:typography);box=box.isEmpty ? rect:box.union(rect)
            }
            return box.isEmpty || box.isNull ? nil:box
        }
    }
    #if MAC_BEATS_RENDER_FIXTURE
    /// Glyph-only layers exclude paper/ornaments so a blank word cannot pass
    /// the regression simply because its card or background contains pixels.
    func fixtureGlyphLayers() -> [Int: CALayer] {
        Dictionary(uniqueKeysWithValues: selected.compactMap { index in
            guard let node = nodes[index] else { return nil }
            let group = CALayer(); group.opacity = node.root.opacity; group.transform = node.root.transform
            for glyph in [node.text, node.fill, node.outline, node.glow, node.echo, node.charge] where !glyph.isHidden && glyph.opacity > 0.001 {
                group.addSublayer(ConstellationRendererView.copyPresentation(glyph))
            }
            for letter in node.letters where !letter.root.isHidden && !letter.text.isHidden {
                let ink = CALayer(); ink.position = letter.root.position; ink.transform = letter.root.transform
                ink.opacity = letter.root.opacity; ink.addSublayer(ConstellationRendererView.copyPresentation(letter.text)); group.addSublayer(ink)
            }
            return (index, group)
        })
    }
    #endif
    func typographyLayerSnapshot() -> CALayer {ConstellationRendererView.copyPresentation(typography)}
    func setTypographyHandoffOpacity(_ value: Float) { typography.opacity = value;brushPresentation.opacity=value }
    func restTypographyLayerSnapshot() -> CALayer {
        let group=CALayer();group.frame=bounds
        if state.style == .divideInk && legacyArtwork.opacity>0.001 {group.addSublayer(ConstellationRendererView.copyPresentation(brushPresentation))}
        group.addSublayer(typographyLayerSnapshot());return group
    }
    func artworkLayerSnapshot() -> CALayer {ConstellationRendererView.copyPresentation(legacyArtwork)}
    private var blueHeroDiagnostics:[[String:Any]]{
        [(blueHero,blueHeroIndex,"current"),(blueOutgoing,blueOutgoingIndex,"outgoing")].compactMap{node,index,role in
            guard let node else{return nil};return ["index":index,"role":role,"active":state.hasPresentedCue && role == "current","x":node.position.x,"y":node.position.y,"opacity":node.root.opacity,"scale":node.root.transform.m11,"width":node.width,"size":node.size]
        }
    }
    var maximumTextContentsScale: CGFloat {
        nodes.values.flatMap { [$0.text.contentsScale, $0.fill.contentsScale] + $0.letters.map { $0.text.contentsScale } }.max() ?? cacheScale
    }
    private var cacheScale: CGFloat { min(12, displayScale * (state.style == .stackedType ? 2.6 : [.sunflower, .punkRocker].contains(state.style) ? 2.4 : (state.style == .waveform ? 1.8 : 1.65))) }
    init() {
        root.addSublayer(legacyArtwork);root.addSublayer(typography)
        typography.addSublayer(blueAccent.root);blueAccent.root.zPosition = -1;blueAccent.root.isHidden=true
        legacyArtwork.addSublayer(ornament);legacyArtwork.addSublayer(stagecraft.root);legacyArtwork.addSublayer(encore.root);legacyArtwork.addSublayer(wordArt.root)
        ornament.addSublayer(brushPresentation)
        [stroke, accent, detail].forEach {
            ornament.addSublayer($0); $0.fillColor = nil; $0.lineCap = .round; $0.lineJoin = .round
            $0.allowsEdgeAntialiasing = true
        }
    }
    func setDisplayScale(_ scale: CGFloat) {
        displayScale = scale
        scaleLayer(root)
        for node in Array(nodes.values)+[blueHero,blueOutgoing].compactMap({$0})+Array(blueSatellites.values) {
            node.text.contentsScale = cacheScale; node.fill.contentsScale = cacheScale
            node.paintMask.contentsScale=cacheScale
            [node.paper, node.outline, node.glow, node.echo].forEach { $0.contentsScale = cacheScale }
            node.letters.forEach { $0.text.contentsScale = cacheScale; $0.paper.contentsScale = cacheScale; $0.grain.contentsScale = cacheScale }
        }
    }
    private func scaleLayer(_ layer: CALayer) {
        layer.contentsScale = displayScale; layer.rasterizationScale = displayScale
        layer.sublayers?.forEach(scaleLayer)
        if let mask = layer.mask { scaleLayer(mask) }
    }
    func update(_ next: LyricRenderState, bounds: CGRect, displayScale: CGFloat) {
        let song = next.words != state.words, style = next.style != state.style || (next.style == .blueLock && next.blueLockDesign != state.blueLockDesign)
        let layout = song || style || next.fontName != state.fontName || next.fontScale != state.fontScale || next.typographyReferenceSize != state.typographyReferenceSize || next.designIteration != state.designIteration || next.styleRefinement != state.styleRefinement || next.compositionIteration != state.compositionIteration || next.sceneRefinement != state.sceneRefinement || next.wordArtRefinement != state.wordArtRefinement || next.expandedContext != state.expandedContext || next.isUntimed != state.isUntimed || next.lightBackground != state.lightBackground || self.bounds.size != bounds.size
        let changedWord = next.activeIndex != state.activeIndex, rest = next.isLyricRest != state.isLyricRest
        let elapsed = next.playbackTime - state.playbackTime
        progressRate = !changedWord && next.playing && elapsed > 0.001 && elapsed < 0.5 && next.progress >= state.progress
            ? min(24, max(0, (next.progress - state.progress) / elapsed)) : 0
        let receipt = ProcessInfo.processInfo.systemUptime
        if song || style { lastPunkCueReceipt=0;rapidPunkPressure=0;rapidPunkTarget=0 }
        if changedWord && next.style == .punkRocker {
            let interval=receipt-lastPunkCueReceipt
            if lastPunkCueReceipt>0 && interval<0.26 { rapidPunkTarget=max(rapidPunkTarget,min(1,(0.26-interval)/0.12)) }
            lastPunkCueReceipt=receipt
        }
        progressReceipt = receipt
        if next.isLyricRest && (rest || song || changedWord), next.words.indices.contains(next.activeIndex) {
            let line = next.words[next.activeIndex].lineID
            restLineIndexes = next.words.indices.filter { next.words[$0].lineID == line }
        }
        if song || style { restMix = 0 }
        state = next; if state.isLyricRest { state.progress = 0 }; self.bounds = bounds
        if song {
            rowMetricContext = nil
            rowMetricWidths.removeAll(keepingCapacity: !next.words.isEmpty)
        }
        if song || style {
            wordArt.invalidateAssociations()
            nodes.values.forEach { $0.root.removeFromSuperlayer() }; nodes.removeAll()
            brushes.values.forEach { $0.root.removeFromSuperlayer() }; brushes.removeAll()
            presence = song ? 0 : 0.2
            blueHero?.root.removeFromSuperlayer();blueOutgoing?.root.removeFromSuperlayer();blueHero=nil;blueOutgoing=nil;blueHeroIndex = -1;blueOutgoingIndex = -1;blueContextKey=""
            blueSatellites.values.forEach{$0.root.removeFromSuperlayer()};blueSatellites.removeAll()
            blueDecorAssigned=false
        }
        if layout { buildRows() }
        activeRow = rowOf[state.activeIndex] ?? 0
        if song || style || abs(Double(state.activeIndex)-scrollIndex)>8 {
            narutoRowPosition=Double(activeRow);narutoRowVelocity=0
        }
        if song || style || abs(Double(state.activeIndex) - scrollIndex) > 8 {
            rowPosition = Double(activeRow); scrollIndex = Double(state.activeIndex)
        }
        if layout || changedWord || rest { selectWords() }
        if displayScale != self.displayScale { setDisplayScale(displayScale) }
        if layout {for(index,node)in nodes{configure(node,index:index)}}
        if hasFixedHero && state.words.indices.contains(state.activeIndex){
            let key=selected.sorted().map(String.init).joined(separator:",")
            if key != blueContextKey{blueContextKey=key;blueContextAge=song || style ? 1:0}
            if blueHeroIndex != state.activeIndex {
                blueOutgoing?.root.removeFromSuperlayer();blueOutgoing=blueHero;blueOutgoingIndex=blueHeroIndex
                blueHero=Word();blueHeroIndex=state.activeIndex;blueHeroAge=song || style ? 1:0
                if let hero=blueHero{scaleLayer(hero.root);configure(hero,index:blueHeroIndex);hero.position=CGPoint(x:bounds.midX,y:fixedHeroY);hero.root.position=hero.position;hero.root.opacity=0;typography.addSublayer(hero.root)}
            } else if layout,let hero=blueHero{configure(hero,index:blueHeroIndex)}
        }
        if state.style == .blueLock && hasFixedHero {synchronizeBlueSatellites()}
        else {blueAccent.root.isHidden=true}
    }
    private var hasFixedHero:Bool{state.compositionIteration>=2 && (state.style == .blueLock || state.style == .alchemy && state.sceneRefinement>=2)}
    private var fixedHeroY:CGFloat{focusY(state.style == .alchemy ? 0.50:0.55)}
    private var baseSize: CGFloat {
        switch state.style {
        case .divideInk: return state.sceneRefinement>=2 ? 76:62
        case .sunflower: return 104
        case .spiderVerse: return state.styleRefinement >= 2 ? 144 : 118
        case .sharks: return 96
        case .stackedType: return 172
        case .waveform: return 48
        case .simple: return 30 + CGFloat(state.designIteration) * 1.2
        case .afterHours: return 46
        case .punkRocker: return state.styleRefinement >= 2 ? 138 : 102
        case .moonwalk:return state.sceneRefinement>=2 ? 102:state.styleRefinement>=2 ? 100:94
        case .blueLock: return state.styleRefinement >= 2 ? 170 : 142
        case .alchemy: return state.styleRefinement >= 2 ? 112 : 82
        case .shinobi: return state.sceneRefinement>=2 ? 96:86
        case .haikyuu: return 110
        case .jjk: return 128
        default: return 40
        }
    }
    private var unitSize: CGFloat { max(0.1, bounds.width / 1600) }
    private var typographySize: CGSize { state.typographySize(fallback: bounds.size) }
    private var nominalSize: CGFloat { baseSize * max(0.1, typographySize.width / 1600) * CGFloat(max(0.45, min(1.8, state.fontScale))) }
    private func contextRadius(default value: Int, spacing: CGFloat) -> Int {
        guard state.hasTypographyReference else { return value }
        return max(0, min(5, Int(bounds.height * 0.25 / max(1, typographySize.height * spacing))))
    }
    private func chosenFont(size: CGFloat) -> NSFont {
        let weight: NSFont.Weight
        switch state.style {
        case .spiderVerse: weight = .medium
        case .divideInk, .sunflower, .stackedType: weight = .black
        case .simple: weight = .bold
        default: weight = .semibold
        }
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if ["SF Pro", "System", "SF Pro Display"].contains(state.fontName) {
            let native: String?
            switch state.style {
            case .divideInk: native = "Noteworthy-Light"
            case .sunflower: native = "DINCondensed-Bold"
            case .spiderVerse: native = "Futura-CondensedExtraBold"
            case .sharks: native = state.sceneRefinement>=2 ? "AvenirNextCondensed-UltraLight":"AvenirNextCondensed-UltraLight"
            case .afterHours: native = "Noteworthy-Light"
            case .punkRocker: native = "AmericanTypewriter-Bold"
            case .moonwalk:native=state.sceneRefinement>=2 ? "Phosphate-Inline":state.styleRefinement>=2 ? "Didot-Bold":"Didot-Italic"
            case .blueLock: native=state.blueLockDesign.typefaceName
            case .alchemy: native = state.sceneRefinement>=2 ? "Copperplate-Bold":"Baskerville-SemiBold"
            case .shinobi: native = state.sceneRefinement>=2 ? "Chalkduster":"MarkerFelt-Wide"
            case .haikyuu: native = "Futura-CondensedExtraBold"
            case .jjk: native = "TimesNewRomanPS-BoldMT"
            default: native = nil
            }
            if let native, let designed = LyricRenderQuality.installedFont(native, size: size) { return designed }
            if state.style == .divideInk || state.style == .spiderVerse {
                return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
            }
            return base
        }
        if state.fontName == "SF Rounded" || state.fontName == "New York" {
            return base.fontDescriptor.withDesign(state.fontName == "SF Rounded" ? .rounded : .serif)
                .flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
        return LyricRenderQuality.installedFont(state.fontName, size: size) ?? base
    }
    private func displayText(_ text: String) -> String {
        if state.style == .moonwalk && state.styleRefinement>=2{return text.uppercased()}
        if state.style == .punkRocker && state.designIteration >= 5 {
            return text.uppercased().enumerated().map { offset, character in
                let glyph = String(character)
                return offset % 3 == 1 ? glyph.lowercased() : glyph
            }.joined()
        }
        return ([.divideInk, .sunflower, .spiderVerse, .sharks, .afterHours, .punkRocker, .blueLock, .alchemy, .shinobi, .haikyuu, .jjk].contains(state.style)) ? text.uppercased() : text
    }
    private var tracking: CGFloat {
        switch state.style {
        case .divideInk: return state.sceneRefinement>=2 ? 0.20:0.10
        case .sharks: return state.sceneRefinement>=2 ? 0.10:0.045
        case .afterHours: return 0.075
        case .sunflower: return 0.025
        case .alchemy: return 0.055
        case .blueLock, .haikyuu: return -0.015
        case .moonwalk: return 0.015
        default: return 0
        }
    }
    private func punkFont(offset: Int, size: CGFloat) -> NSFont {
        let names = ["AmericanTypewriter-Bold", "Georgia-Bold", "Futura-CondensedExtraBold", "HelveticaNeue-CondensedBold"]
        let name = names[state.designIteration >= 2 ? offset % names.count : 0]
        return LyricRenderQuality.installedFont(name, size: size) ?? NSFont.systemFont(ofSize: size, weight: .black)
    }
    private func punkHeight(_ offset: Int) -> CGFloat {
        guard state.styleRefinement >= 3 else { return 1 }
        return [1.22, 0.82, 1.10, 1.36, 0.94, 1.18][offset % 6]
    }
    private func measured(_ source: String, font: NSFont) -> CGFloat {
        let text = displayText(source)
        if state.style == .punkRocker && text.count <= 24 {
            return text.enumerated().reduce(CGFloat.zero) { partial, item in
                partial + max(font.pointSize * 0.36, (String(item.element) as NSString).size(withAttributes: [.font: punkFont(offset: item.offset, size: font.pointSize * punkHeight(item.offset))]).width + font.pointSize * 0.12)
            }
        }
        return (text as NSString).size(withAttributes: [.font: font, .kern: font.pointSize * tracking]).width
    }
    private func buildRows() {
        rowLayoutPasses += 1
        rows.removeAll(keepingCapacity: true); rowOf.removeAll(keepingCapacity: true)
        let font = chosenFont(size: nominalSize), gap = nominalSize * 0.32
        if state.isUntimed {
            rows = state.words.indices.map { [$0] }; rowOf = Dictionary(uniqueKeysWithValues: state.words.indices.map { ($0, $0) })
            untimedHeights = state.words.map { word in
                let rect = (word.text as NSString).boundingRect(with: NSSize(width: max(80, bounds.width * 0.72), height: 10000),
                    options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
                return min(bounds.height * 0.52, max(nominalSize * 1.5, ceil(rect.height + nominalSize * 0.35)))
            }
            return
        }
        let metricContext = RowMetricContext(font: font, style: state.style, tracking: tracking,
            locale: Locale.current.identifier, designIteration: state.designIteration, styleRefinement: state.styleRefinement)
        if rowMetricContext != metricContext || rowMetricWidths.count != state.words.count {
            rowMetricWidths = state.words.map { measured($0.text, font: font) }
            rowMetricContext = metricContext
            rowMetricWordsMeasured += state.words.count
        } else {
            rowMetricCacheHits += 1
        }
        let maxWords = state.style == .simple ? 12 : state.style == .punkRocker ? (state.styleRefinement>=2 ? 2:4):state.style == .moonwalk && state.styleRefinement>=2 ? 4:state.style == .sharks ? 5:7
        let maxWidth = bounds.width * (state.style == .simple ? 0.61 : 0.66)
        var current: [Int] = [], width: CGFloat = 0, lineID: Int?
        func flush() {
            guard !current.isEmpty else { return }
            let row = rows.count; current.forEach { rowOf[$0] = row }; rows.append(current)
            current.removeAll(keepingCapacity: true); width = 0
        }
        for (index, word) in state.words.enumerated() {
            let wordWidth = min(maxWidth, rowMetricWidths[index])
            if !current.isEmpty && (word.lineID != lineID || current.count >= maxWords || width + gap + wordWidth > maxWidth) { flush() }
            lineID = word.lineID; current.append(index); width += (current.count > 1 ? gap : 0) + wordWidth
        }
        flush()
    }
    private func selectWords() {
        selected.removeAll(keepingCapacity: true)
        guard state.words.indices.contains(state.activeIndex) else { return }
        if state.isLyricRest { selected = Set(restLineIndexes) }
        else if state.isUntimed {
            var height: CGFloat = 0
            for index in state.words.indices.prefix(12) {
                let next = untimedHeights[index] + nominalSize * 0.45
                if !selected.isEmpty && height + next > bounds.height * 0.60 { break }
                selected.insert(index); height += next
            }
        } else if state.style == .spiderVerse && state.styleRefinement>=2 && !rows.isEmpty {
            // A comic page contains complete measured phrase rows, with a
            // smaller source row above/below. Words no longer take turns alone.
            for row in max(0,activeRow-1)...min(rows.count-1,activeRow+1){selected.formUnion(rows[row])}
        } else if state.compositionIteration>=2 && state.style == .spiderVerse {
            selected=Set(max(0,state.activeIndex-1)...min(state.words.count-1,state.activeIndex+1))
        } else if state.compositionIteration>=2 && state.style == .alchemy {
            selected=Set(max(0,state.activeIndex-2)...min(state.words.count-1,state.activeIndex+2))
        } else if state.compositionIteration>=2 && state.style == .blueLock {
            let line=state.words[state.activeIndex].lineID,candidates=state.words.indices.filter{state.words[$0].lineID==line}
            let slot=candidates.firstIndex(of:state.activeIndex) ?? 0,start=(slot/8)*8
            selected=Set(candidates.dropFirst(start).prefix(8))
        } else if [.spiderVerse, .stackedType, .blueLock, .jjk].contains(state.style) {
            let radius = state.expandedContext ? (state.style == .spiderVerse && state.styleRefinement >= 2 ? 2 : 4) : ([.blueLock, .jjk].contains(state.style) ? 2 : state.style == .stackedType ? contextRadius(default: 1, spacing: 0.165) : 1)
            selected = Set(max(0, state.activeIndex - radius)...min(state.words.count - 1, state.activeIndex + radius))
        } else if !rows.isEmpty {
            let radius = state.expandedContext ? (state.style == .simple ? 4 : state.style == .punkRocker && state.styleRefinement >= 2 ? 1 : 2)
                : state.style == .simple ? contextRadius(default: state.designIteration < 3 ? 1 : 2, spacing: 0.085) : contextRadius(default: 1, spacing: 0.145)
            for row in max(0, activeRow - radius)...min(rows.count - 1, activeRow + radius) { selected.formUnion(rows[row]) }
        }
        var inserted: [Int] = []
        for index in selected where nodes[index] == nil {
            let node = Word(); nodes[index] = node; typography.addSublayer(node.root)
            scaleLayer(node.root)
            configure(node, index: index)
            inserted.append(index)
        }
        let targets = rowTargets(time: 0, motion: 0)
        for index in inserted {
            let relative = Double(index) - scrollIndex, node = nodes[index]!
            if state.style == .spiderVerse && state.styleRefinement>=2 {node.position=targets[index] ?? CGPoint(x:bounds.midX,y:bounds.height*0.50)}
            else if state.style == .spiderVerse && state.compositionIteration>=2 {
                node.position=CGPoint(x:index==state.activeIndex ? bounds.midX:bounds.width*(index<state.activeIndex ? 0.27:0.73),y:bounds.height*(index==state.activeIndex ? 0.60:0.24))
            } else if state.style == .spiderVerse {
                node.position = CGPoint(x: bounds.midX + tanh(relative) * bounds.width * 0.24,
                    y: bounds.height * 0.48 - max(-1.2, min(1.2, relative)) * bounds.height * 0.15)
            } else if state.style == .stackedType {
                node.position = CGPoint(x: bounds.width * (0.49 + sin(Double(index) * 1.7) * 0.055), y: bounds.height * 0.48 - relative * typographySize.height * 0.165)
            } else { node.position = targets[index] ?? CGPoint(x: bounds.midX, y: bounds.height * 0.47) }
            if hasFixedHero{node.root.position=node.position;node.root.opacity=0}
        }
        for (index, node) in nodes where !selected.contains(index) && (node.presence < 0.004 || abs(index - state.activeIndex) > 80) {
            node.root.removeFromSuperlayer(); nodes.removeValue(forKey: index)
        }
        if nodes.count > 96 {
            let outgoing = nodes.keys.filter { !selected.contains($0) }.sorted { abs($0 - state.activeIndex) > abs($1 - state.activeIndex) }
            for index in outgoing.prefix(nodes.count - 96) { nodes.removeValue(forKey: index)?.root.removeFromSuperlayer() }
        }
    }
    private func configure(_ node: Word, index: Int) {
        guard state.words.indices.contains(index) else { return }
        let text = displayText(state.words[index].text.trimmingCharacters(in: .whitespacesAndNewlines))
        let usesLetters = (state.style == .waveform || state.style == .punkRocker || state.style == .divideInk && state.sceneRefinement>=2) && text.count <= 24
        node.text.contentsScale = cacheScale; node.fill.contentsScale = cacheScale
        node.fillMask.contentsScale = cacheScale;node.charge.contentsScale=cacheScale;node.chargeMask.contentsScale=cacheScale
        [node.paper, node.outline, node.glow, node.echo].forEach { $0.contentsScale = cacheScale }
        var size = nominalSize, font = chosenFont(size: size)
        let maximum = bounds.width * (state.style == .spiderVerse ? 0.59 : 0.65)
        let width = measured(text, font: font)
        if !state.isUntimed && width > maximum { size *= maximum / width; font = chosenFont(size: size) }
        let targetHeight = state.isUntimed && untimedHeights.indices.contains(index) ? untimedHeights[index] : ceil(size * 1.5)
        let token = "\(text)|\(state.style.rawValue)|\(state.fontName)|\(size)|\(state.isUntimed ? bounds.width : 0)|\(targetHeight)|\(state.isUntimed)|\(state.designIteration)|\(state.styleRefinement)|\(state.sceneRefinement)|\(state.wordArtRefinement)|\(state.style == .blueLock ? state.blueLockDesign.rawValue:"")"
        guard token != node.configured else { return }
        glyphConfigurations += 1
        node.configured = token
        node.root.isHidden = text.isEmpty
        node.size = size; node.width = state.isUntimed ? bounds.width * 0.72 : measured(text, font: font)
        node.height = targetHeight
        let textBounds = CGRect(x: 0, y: 0, width: ceil(node.width + (state.isUntimed ? 0 : size * 0.6)), height: node.height)
        for item in [node.text, node.fill] {
            item.string = tracking == 0 ? text : NSAttributedString(string: text, attributes: [.font: font, .kern: size * tracking])
            item.font = CTFontCreateWithName(font.fontName as CFString, size, nil)
            item.fontSize = size; item.bounds = textBounds; item.position = .zero
            item.isWrapped = state.isUntimed; item.truncationMode = state.isUntimed ? .end : .none
        }
        if !usesLetters && (state.style.rendererIndex >= 18 || state.style == .spiderVerse || state.style == .stackedType || [.divideInk, .sunflower, .sharks, .afterHours].contains(state.style)) {
            let outline = glyphPath(text, font: font)
            node.outline.path=outline
            if state.style == .blueLock {node.glow.path=nil;node.echo.path=nil;node.charge.path=nil}
            else {node.glow.path=outline;node.echo.path=outline;node.charge.path=outline}
            if state.style == .moonwalk && state.sceneRefinement>=2,let solid=LyricRenderQuality.installedFont("Phosphate-Solid",size:size){node.glow.path=glyphPath(text,font:solid)}
        } else { node.outline.path = nil; node.glow.path = nil; node.echo.path = nil; node.charge.path = nil }
        node.paper.path = state.style == .blueLock ? nil:paperRect(width:node.width+size*0.36,height:size*1.22,seed:index)
        node.paper.mask=nil;node.paintMask.fillColor=NSColor.white.cgColor;node.paintMask.contentsScale=cacheScale
        if state.style == .divideInk && state.sceneRefinement>=9{
            let underline=CGMutablePath();underline.move(to:CGPoint(x:-node.width/2,y:-size*0.42));underline.addLine(to:CGPoint(x:node.width/2,y:-size*0.42));node.paper.path=underline
        }
        node.letters.forEach { $0.root.removeFromSuperlayer() }; node.letters.removeAll()
        if usesLetters {
            for (offset, character) in text.enumerated() {
                let letter = Letter(), value = String(character)
                scaleLayer(letter.root); letter.paper.contentsScale = cacheScale
                letter.heightFactor = state.style == .punkRocker ? punkHeight(offset):state.style == .divideInk ? 0.94+seed(index*47+offset)*0.12:1
                let letterSize = size * letter.heightFactor
                let letterFont = state.style == .punkRocker ? punkFont(offset: offset, size: letterSize) : font
                letter.advance = max(size * (state.style == .punkRocker ? 0.36 : 0.25), (value as NSString).size(withAttributes: [.font: letterFont]).width + size * (state.style == .punkRocker ? 0.12:state.style == .divideInk ? tracking:0.01))
                letter.text.contentsScale = cacheScale; letter.text.string = value
                letter.text.font = CTFontCreateWithName(letterFont.fontName as CFString, letterSize, nil); letter.text.fontSize = letterSize
                letter.text.bounds = CGRect(x: 0, y: 0, width: ceil(letter.advance + size * 0.2), height: ceil(letterSize * 1.5))
                letter.text.position = CGPoint(x: 0, y: -size * 0.05)
                letter.paper.path = paperRect(width: letter.advance - size * 0.025, height: letterSize * 1.22, seed: index * 31 + offset)
                let scratches = CGMutablePath()
                for mark in 0..<6 {
                    let x = (seed(offset * 31 + mark) - 0.5) * letter.advance * 0.9
                    let y = (seed(offset * 17 + mark + 8) - 0.5) * size
                    scratches.move(to: CGPoint(x: x, y: y)); scratches.addLine(to: CGPoint(x: x + size * 0.14, y: y + size * 0.03))
                }
                letter.grain.path = scratches; letter.grain.fillColor = nil; letter.grain.lineWidth = max(0.4, size * 0.007)
                letter.grain.contentsScale = cacheScale
                node.root.addSublayer(letter.root); node.letters.append(letter)
            }
            node.width = node.letters.reduce(0) { $0 + $1.advance }
        }
        if state.style == .divideInk && state.wordArtRefinement>=2{
            var paint=brushPath(width:node.width+size*0.30,height:size*1.34,seed:index+911)
            if state.wordArtRefinement>=5{
                let dry=CGMutablePath()
                for i in 0..<19{let y=(seed(index*47+i)-0.5)*size*1.18,side:CGFloat=i%2==0 ? -1:1;dry.addRect(CGRect(x:side*node.width*0.48-size*0.14,y:y,width:size*(0.18+seed(i+41)*0.44),height:max(0.6,size*0.012)))}
                paint=paint.subtracting(dry)
            }
            node.paper.path=paint
            if state.wordArtRefinement>=4{
                node.paintMask.path=CGPath(rect:CGRect(x:-(node.width+size*0.66)/2,y:-size*1.55/2,width:node.width+size*0.66,height:size*1.55),transform:nil)
                node.paper.mask=node.paintMask
            }
        }
        let vector = state.style.rendererIndex >= 18 || state.style == .spiderVerse || state.style == .stackedType || [.divideInk, .sunflower, .sharks, .afterHours].contains(state.style)
        node.text.isHidden = vector || !node.letters.isEmpty
        node.fill.isHidden = state.style != .simple
        node.outline.isHidden = !vector || !node.letters.isEmpty
        node.glow.isHidden = !([.spiderVerse,.sunflower,.blueLock,.alchemy,.shinobi,.jjk].contains(state.style) || state.style == .moonwalk && state.sceneRefinement>=2)
        node.echo.isHidden = ![.spiderVerse, .sunflower, .blueLock, .alchemy, .shinobi, .jjk].contains(state.style)
        // Footer glyphs stay single-ink even during a viewport reconfiguration
        // between display callbacks. The fixed hero keeps its colored echoes.
        if state.style == .blueLock {
            node.glow.isHidden=true;node.echo.isHidden=true
        }
        node.paper.isHidden = !(state.style == .spiderVerse && state.styleRefinement<2 || state.style == .divideInk && (state.sceneRefinement>=9 || state.wordArtRefinement>=2))
        node.charge.isHidden = state.style != .alchemy || state.styleRefinement<4
        if state.style == .shinobi {
            // A single exact Chalkduster fill keeps the paper edge crisp and
            // avoids drawing its complex contours three times per word.
            node.glow.isHidden=true;node.echo.isHidden=true
        }
        node.textInk = !state.isUntimed && node.text.isHidden && node.fill.isHidden ? .null:LyricContextInkBounds.ink(node.text)
        node.outlineInk = node.outline.path?.boundingBoxOfPath ?? .null
        if (state.style == .shinobi || state.style == .blueLock),!node.outlineInk.isNull,!node.outlineInk.isEmpty {
            // Zero-sized translucent parents can cause full-canvas backing
            // work. Centered bounds keep local0 as the unchanged transform pivot.
            let halfWidth=max(abs(node.outlineInk.minX),abs(node.outlineInk.maxX))+4*unitSize
            let halfHeight=max(abs(node.outlineInk.minY),abs(node.outlineInk.maxY))+4*unitSize
            node.root.bounds=CGRect(x:-halfWidth,y:-halfHeight,width:halfWidth*2,height:halfHeight*2)
        }
        for letter in node.letters {letter.textInk = LyricContextInkBounds.ink(letter.text)}
    }
    func render(delta: Double, settled: Bool, time: Double, motion: Double) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let ease = settled ? 1 : 1 - exp(-delta * 12), t = motion > 0 ? time : 0, u = unitSize
        restMix += ((state.isLyricRest ? 1.0 : 0.0)-restMix)*ease
        if settled {rapidPunkPressure=0;rapidPunkTarget=0}
        else {rapidPunkTarget *= exp(-delta*2.4);rapidPunkPressure += (rapidPunkTarget-rapidPunkPressure)*(1-exp(-delta*24))}
        rowPosition += (Double(activeRow) - rowPosition) * ease
        if state.style == .shinobi {
            if settled {narutoRowPosition=Double(activeRow);narutoRowVelocity=0}
            else {
                let omega=26.0,difference=narutoRowPosition-Double(activeRow)
                let step=(narutoRowVelocity+omega*difference)*delta,decay=exp(-omega*delta)
                narutoRowPosition=Double(activeRow)+(difference+step)*decay
                narutoRowVelocity=(narutoRowVelocity-omega*step)*decay
            }
        }
        scrollIndex += (Double(state.activeIndex) - scrollIndex) * ease
        energy += (unit(state.energy) - energy) * (settled ? 1 : 1 - exp(-delta * 8))
        beat += (unit(state.beat) - beat) * (settled ? 1 : 1 - exp(-delta * 15))
        presence += (1 - presence) * ease
        if hasFixedHero {blueHeroAge=settled ? 1:blueHeroAge+delta;blueContextAge=settled ? 1:blueContextAge+delta}
        let cachedInk = state.style == .shinobi ? resolvedNarutoInk() : nil
        let white = cachedInk?.white ?? (state.lightBackground ? state.primary : (state.primary.blended(withFraction: 0.91, of: .white) ?? .white))
        let color = cachedInk?.color ?? (state.lightBackground
            ? (state.highlight.blended(withFraction: 0.22, of: .black) ?? state.primary)
            : (state.highlight.blended(withFraction: 0.26, of: .white) ?? .white))
        let progress = settled || !state.playing ? unit(state.progress)
            : unit(state.progress + min(0.08, max(0, ProcessInfo.processInfo.systemUptime - progressReceipt) * progressRate))
        CATransaction.begin(); CATransaction.setDisableActions(true)
        root.frame = bounds; typography.frame = bounds; ornament.frame = bounds;brushPresentation.frame=bounds
        var perspective = CATransform3DIdentity
        if state.style == .sunflower {
            perspective.m34 = -1 / max(900, bounds.width * 1.2)
            perspective = CATransform3DRotate(perspective, 0.38, 1, 0, 0)
            perspective = CATransform3DRotate(perspective, -0.045, 0, 0, 1)
        }
        typography.sublayerTransform = perspective
        root.opacity = state.words.indices.contains(state.activeIndex) ? Float(unit(state.opacity) * presence) : 0
        for (index, node) in nodes {
            // Outgoing letters/paint keep their own last cue phase. Reading the
            // next word's reset progress here makes retained glyphs jump.
            if state.hasPresentedCue && index == state.activeIndex { node.cueProgress = progress }
            node.focus += ((state.hasPresentedCue && index == state.activeIndex ? 1.0 : 0.0) - node.focus) * ease
            node.cueEmphasis += ((state.hasPresentedCue && index == state.activeIndex ? 1.0 : 0.0) - node.cueEmphasis) * (settled ? 1 : 1-exp(-delta*(state.style == .shinobi ? 48:26)))
            node.rowFocus += ((state.hasPresentedCue && rowOf[index] == activeRow ? 1.0 : 0.0) - node.rowFocus) * ease
            node.presence += ((selected.contains(index) ? 1.0 : 0.0) - node.presence) * ease
            let fillTarget = state.isLyricRest ? 0 : index < state.activeIndex ? 1 : (index == state.activeIndex ? progress : 0)
            node.wordFill += (fillTarget - node.wordFill) * (settled || index == state.activeIndex ? 1 : ease)
        }
        let targets = rowTargets(time: t, motion: motion)
        let restGeometry = restMix > 0.0001 && !(state.style == .blueLock && hasFixedHero) ? LyricRestSentenceGeometry(indexes: restLineIndexes.filter { nodes[$0] != nil },
            width: { nodes[$0]?.width ?? 0 }, fontSize: nominalSize, bounds: bounds, centerY: focusY(0.48)) : nil
        for (index, node) in nodes {
            if state.style == .blueLock && hasFixedHero {
                renderBlueFooter(node,index:index,target:targets[index] ?? node.position)
                continue
            }
            let f = node.focus, inkFocus = node.cueEmphasis, cueProgress = node.cueProgress, relative = Double(index) - scrollIndex
            let rowRelative = Double(rowOf[index] ?? activeRow) - (state.style == .shinobi ? narutoRowPosition:rowPosition)
            var target: CGPoint, scale: CGFloat, alpha: Double, angle: Double
            switch state.style {
            case .blueLock, .jjk:
                if hasFixedHero {
                    target=targets[index] ?? node.position
                    scale=Double(blueFooterLayout().scale)
                    // Source-aligned context is readable on its first frame.
                    // Retiring text is a faint trace, never the dominant page.
                    let entering=unit(blueContextAge/0.05)
                    let pageAlpha=selected.contains(index) ? 0.88+0.12*entering:0.12*max(0,1-blueContextAge/0.04)
                    alpha=(state.hasPresentedCue && index==state.activeIndex ? 1:0.78)*pageAlpha;angle=0
                } else {
                    let side=relative<0 ? -1.0:1.0
                    target=CGPoint(x:bounds.midX+side*bounds.width*(0.20+min(0.12,abs(relative)*0.025))*(1-f),y:focusY(0.49)-relative*bounds.height*(state.expandedContext ? 0.06:0.12))
                    scale=0.30+f*0.78;alpha=max(0.28,0.70-abs(relative)*0.14)+f*0.30;angle=state.style == .blueLock ? -0.065:0.018+sin(t*0.34)*0.008*motion
                }
            case .spiderVerse:
                if state.styleRefinement>=2 {
                    target=targets[index] ?? CGPoint(x:bounds.midX,y:focusY(0.5))
                    scale=0.72+node.rowFocus*0.22+f*0.10;alpha=0.28+node.rowFocus*0.58+f*0.14;angle = -0.018
                } else if state.compositionIteration>=2 {
                    let current=index==state.activeIndex
                    let hop=state.compositionIteration>=3 ? sin(f * .pi)*bounds.height*0.035*motion:0
                    target=CGPoint(x:current ? bounds.midX:bounds.width*(index<state.activeIndex ? 0.27:0.73),y:bounds.height*(current ? 0.60:0.24)+hop)
                    scale=0.29+f*0.71;alpha=0.30+f*0.70;angle = -0.025+(index<state.activeIndex ? (1-f)*0.05:0)
                } else {
                    target=CGPoint(x:bounds.midX+tanh(relative*0.8)*bounds.width*0.26*(1-f),y:focusY(0.48)-relative*(state.styleRefinement>=2 ? max(bounds.height*0.145,nominalSize*1.06):bounds.height*(state.expandedContext ? 0.072:0.125))+sin(t*0.34)*2*u*motion)
                    scale=0.34+f*0.66;alpha=0.44+f*0.56;angle = -0.045+relative*0.025
                }
            case .stackedType:
                target = CGPoint(x: bounds.width * (0.49 + sin(Double(index) * 1.7) * 0.055),
                    y: focusY(0.48) - relative * typographySize.height * 0.165 + sin(t * 0.34) * 2 * u * motion)
                scale = 0.78 + f * 0.22; alpha = max(0, 0.82 - abs(relative) * 0.20) + f * 0.18; angle = -0.035
            default:
                target = targets[index] ?? CGPoint(x: bounds.midX, y: focusY(0.47))
                switch state.style {
                case .divideInk: scale = 0.98 + f * 0.035; alpha = max(0.20, 0.94 - abs(rowRelative) * 0.48) + f * 0.06
                    angle = (Double(seed(index + 8)) - 0.5) * 0.016 + sin(t * 0.45 + Double(index)) * 0.003 * motion
                case .sunflower: scale = 0.92 + node.rowFocus * 0.08 + f * 0.025; alpha = max(0.24, 1 - abs(rowRelative) * 0.46)
                    angle = sin(t * 0.3) * 0.004 * motion
                case .sharks:
                    scale = 0.78 + node.rowFocus * 0.22 + f * 0.035; alpha = 0.26 + node.rowFocus * 0.74
                    let row = rows[rowOf[index] ?? 0], column = Double(row.firstIndex(of: index) ?? 0) - Double(row.count - 1) / 2
                    angle = -column * 0.085 + sin(t * 0.25) * 0.007 * motion
                case .punkRocker:
                    scale = state.styleRefinement >= 2 ? 0.52 + node.rowFocus * 0.16 + f * 0.52 : 0.88 + node.rowFocus * 0.12 + f * 0.06; alpha = max(0.18, 1 - abs(rowRelative) * 0.48)
                    angle = (Double(seed(index + 9)) - 0.5) * 0.06 + sin(t * 0.55 + Double(index)) * 0.014 * motion
                case .moonwalk:
                    scale=0.82+node.rowFocus*0.16+f*(state.styleRefinement>=9 ? 0.10:0.06); alpha = max(0.24, 1 - abs(rowRelative) * 0.40)
                    angle = -0.015
                case .alchemy:
                    if state.compositionIteration>=2 {
                        scale=state.sceneRefinement>=2 ? 0.28:0.28+f*0.86;alpha=state.sceneRefinement>=2 ? (index==state.activeIndex ? 0:0.30*(selected.contains(index) ? unit((blueContextAge-0.04)/0.06):max(0,1-blueContextAge/0.04))):0.30+f*0.70
                    } else {scale=0.86+node.rowFocus*0.14+f*0.04;alpha=max(0.19,1-abs(rowRelative)*0.48)}
                    angle=0
                case .shinobi:
                    scale=0.96+node.rowFocus*0.04+node.cueEmphasis*0.06;alpha = max(0.22, 1 - abs(rowRelative) * 0.40)
                    angle = (Double(seed(index)) - 0.5) * 0.05
                case .haikyuu:
                    scale=0.90+node.rowFocus*0.10+f*(state.compositionIteration>=3 ? 0.20:0.08);alpha = max(0.23, 1 - abs(rowRelative) * 0.40); angle = -0.025
                case .afterHours:
                    scale = 1 + f * 0.025; alpha = max(0.22, 0.94 - abs(rowRelative) * 0.42) + f * 0.06
                    angle = sin(t * 1.1 + Double(index) * 0.71) * 0.006 * motion
                case .waveform: scale = 0.98 + f * 0.10; alpha = max(0.25, 0.9 - abs(rowRelative) * 0.46) + f * 0.1; angle = 0
                default: scale = 1; alpha = max(0.25, 0.98 - abs(rowRelative) * 0.27); angle = 0
                }
            }
            if let restGeometry, let restTarget = restGeometry.positions[index] {
                target.x += (restTarget.x-target.x)*restMix; target.y += (restTarget.y-target.y)*restMix
                scale += (restGeometry.scale-scale)*restMix; alpha += (0.9-alpha)*restMix
            }
            if hasFixedHero || state.style == .shinobi {node.position=target;node.velocity = .zero}
            else if settled { node.position = target; node.velocity = .zero }
            else { move(node, to: target, delta: delta) }
            node.root.position = node.position
            if state.style == .punkRocker {
                // Current paper owns the foreground immediately. Its opacity and
                // retained position remain continuous; outgoing paper releases
                // emphasis quickly during short cues instead of covering glyphs.
                node.root.zPosition = state.hasPresentedCue && index == state.activeIndex ? 100 : CGFloat(node.focus*5)
                let contextDim = 1-rapidPunkPressure*(1-node.cueEmphasis)*0.76
                let targetAlpha = state.hasPresentedCue && index == state.activeIndex ? 1 : node.presence*min(1,max(0,alpha))*contextDim
                node.visualAlpha += (targetAlpha-node.visualAlpha)*(settled ? 1 : 1-exp(-delta*28))
                node.root.opacity=Float(node.visualAlpha)
            } else {
                node.root.zPosition=(state.compositionIteration>=2 && [.blueLock,.spiderVerse,.alchemy].contains(state.style) || state.sceneRefinement>=2 && [.shinobi,.divideInk,.moonwalk,.sharks].contains(state.style) || state.wordArtRefinement>=2 && state.style == .sunflower) && state.hasPresentedCue && index==state.activeIndex ? 100:0
                node.root.opacity=Float((state.style == .blueLock && hasFixedHero ? 1:node.presence)*min(1,max(0,alpha)))
            }
            node.root.transform = CATransform3DMakeRotation(angle * (motion > 0 ? 1 : 0.65), 0, 0, 1)
            let stretch = state.style == .stackedType ? min(2.4, max(0.82, min(bounds.width * 0.90, typographySize.width * 0.58) / max(1, node.width))) : 1
            let impact = state.style.hasExpressiveRefinement && !(hasFixedHero) && state.style != .shinobi && state.styleRefinement >= 7
                ? CGFloat(sin(min(1, cueProgress * 3.0) * .pi) * f * 0.075 * motion) : 0
            let safeScale = state.style.hasExpressiveRefinement && state.styleRefinement >= 9
                ? min(scale + impact, bounds.width * 0.84 / max(1, node.width), bounds.height * 0.40 / max(1, node.size * (state.style == .punkRocker ? 1.65 : 1.2))) : scale + impact
            let contextRelease = state.style == .punkRocker ? 1-rapidPunkPressure*(1-node.cueEmphasis)*0.12 : 1
            node.root.transform = CATransform3DScale(node.root.transform,safeScale*stretch*contextRelease,safeScale*(state.style == .sharks ? 1.24 : 1)*contextRelease,1)
            node.text.foregroundColor = cachedInk?.whiteCG ?? white.cgColor
            node.text.shadowOpacity = 0
            if state.style == .simple && state.isUntimed {
                node.text.foregroundColor = state.primary.cgColor; node.root.opacity = Float(node.presence)
                node.fill.isHidden = true
            } else if state.style == .simple {
                let muted = NSColor(white: state.lightBackground ? (index < state.activeIndex ? 0.34 : 0.46) : (index < state.activeIndex ? 0.60 : 0.42), alpha: 1)
                node.text.foregroundColor = (muted.blended(withFraction: node.rowFocus, of: white) ?? white).cgColor
                node.fill.foregroundColor = color.cgColor; node.fill.isHidden = node.wordFill < 0.001 || node.rowFocus < 0.001
                node.fill.opacity = Float(node.rowFocus)
                node.fillMask.frame = CGRect(x: 0, y: 0, width: max(0, (node.fill.bounds.width - node.width) / 2 + node.width * CGFloat(node.wordFill)), height: node.fill.bounds.height)
            } else if state.style == .spiderVerse {
                let red = state.highlight.blended(withFraction: 0.48, of: NSColor(srgbRed: 1, green: 0.13, blue: 0.30, alpha: 1)) ?? color
                let cyan = state.primary.blended(withFraction: 0.45, of: NSColor(srgbRed: 0.08, green: 0.83, blue: 0.91, alpha: 1)) ?? white
                node.glow.fillColor = red.cgColor; node.glow.strokeColor = nil; node.glow.shadowOpacity = 0
                node.echo.fillColor = cyan.cgColor; node.echo.strokeColor = nil
                node.glow.position = CGPoint(x: 4.0 * u, y: 2 * u); node.echo.position = CGPoint(x: -4 * u, y: -2 * u)
                node.glow.opacity = Float(0.5 + f * 0.5); node.echo.opacity = Float(0.45 + f * 0.55)
                node.outline.fillColor = white.cgColor; node.outline.strokeColor = NSColor.black.withAlphaComponent(0.7).cgColor; node.outline.lineWidth = 1.1 * u
                node.paper.fillColor = red.withAlphaComponent(state.compositionIteration>=2 ? 0.08+f*0.26:(state.styleRefinement>=3 ? 0.34:0.16)*f).cgColor
                node.paper.strokeColor = red.withAlphaComponent(state.compositionIteration>=2 ? 0.45+f*0.35:0.5*f).cgColor; node.paper.lineWidth = 2 * u
                node.paper.transform = CATransform3DMakeRotation(0.035, 0, 0, 1)
            } else if state.style == .stackedType {
                node.outline.fillColor = white.withAlphaComponent(f).cgColor
                node.outline.strokeColor = color.withAlphaComponent((1 - f) * 0.82).cgColor; node.outline.lineWidth = 1.7 * u
            } else if state.style.rendererIndex >= 18 {
                let tint: NSColor
                if let cachedInk { tint = cachedInk.tint }
                else if state.style == .jjk && state.designIteration >= 5 {
                    tint = state.highlight.blended(withFraction: 0.65, of: NSColor(srgbRed: 0.71, green: 0.30, blue: 1, alpha: 1)) ?? white
                } else { tint = state.lightBackground ? color : (state.highlight.blended(withFraction: 0.20, of: .white) ?? white) }
                let emphasis = state.style == .alchemy ? f*(state.styleRefinement>=2 ? 0.66:0.3) : state.compositionIteration>=3 && [.haikyuu,.shinobi].contains(state.style) ? inkFocus*0.78:0
                node.outline.fillColor = emphasis == 0 && cachedInk != nil ? cachedInk!.restingFillCG : (white.blended(withFraction:emphasis,of:tint) ?? white).cgColor
                node.outline.strokeColor = nil
                if state.style == .blueLock && state.styleRefinement >= 3 {
                    node.outline.strokeColor = NSColor(srgbRed: 0.2, green: 0.72, blue: 1, alpha: 0.9 * f).cgColor
                    node.outline.lineWidth = max(0.5, 1.2 * u)
                    node.glow.position = CGPoint(x: 5 * u, y: -2 * u)
                    node.echo.position = CGPoint(x: -5 * u, y: 2 * u)
                }
                if state.style == .alchemy && state.styleRefinement>=2 {
                    let activation=state.styleRefinement>=3 ? sin(cueProgress * .pi)*f*motion:0
                    node.glow.position=CGPoint(x:0,y:-1.5*u-activation*3*u);node.echo.position=CGPoint(x:0,y:1.5*u+activation*3*u)
                    if state.styleRefinement>=4,let box=node.charge.path?.boundingBoxOfPath {
                        node.charge.fillColor=(tint.blended(withFraction:0.55,of:.white) ?? white).cgColor;node.charge.opacity=Float(f)
                        node.chargeMask.frame=CGRect(x:box.minX,y:box.minY,width:box.width*cueProgress,height:box.height)
                        node.charge.contentsScale=cacheScale;node.chargeMask.contentsScale=cacheScale
                    }
                    node.outline.strokeColor = tint.withAlphaComponent(0.7 * f).cgColor
                    node.outline.lineWidth = 0.75 * u
                    node.glow.fillColor = tint.withAlphaComponent(0.35 * f).cgColor
                    node.echo.fillColor = NSColor.black.withAlphaComponent(0.55 * f).cgColor
                }
                if state.style == .moonwalk && state.sceneRefinement>=2{
                    let gold=NSColor(srgbRed:1,green:0.78,blue:0.30,alpha:1)
                    node.outline.fillColor=(white.blended(withFraction:inkFocus*0.88,of:gold) ?? white).cgColor
                    node.glow.fillColor=gold.withAlphaComponent(inkFocus*0.70).cgColor;node.glow.opacity=Float(inkFocus);node.glow.position = .zero
                }
                if [.blueLock, .shinobi, .jjk].contains(state.style) {
                    node.glow.fillColor = cachedInk?.glowCG ?? tint.withAlphaComponent(0.6).cgColor; node.glow.shadowOpacity = 0
                    node.echo.fillColor = cachedInk?.echoCG ?? state.primary.withAlphaComponent(0.45).cgColor
                    node.glow.position = CGPoint(x: 2.5 * u, y: 0); node.echo.position = CGPoint(x: -2.5 * u, y: -1.5 * u)
                }
            } else if state.style == .sunflower {
                let warm = state.highlight.blended(withFraction: 0.60, of: NSColor(srgbRed: 1, green: 0.79, blue: 0.19, alpha: 1)) ?? color
                let gold = state.lightBackground ? (warm.blended(withFraction: 0.58, of: .black) ?? color) : warm
                node.outline.fillColor = (white.blended(withFraction: inkFocus * 0.82, of: gold) ?? white).cgColor
                node.outline.strokeColor = nil
                node.glow.fillColor = NSColor(srgbRed: 1, green: 0.12, blue: 0.45, alpha: 0.58).cgColor
                node.echo.fillColor = NSColor(srgbRed: 0.14, green: 0.83, blue: 0.96, alpha: 0.58).cgColor
                node.glow.position = CGPoint(x: 2.2 * u, y: -0.6 * u); node.echo.position = CGPoint(x: -2.2 * u, y: 0.6 * u)
                node.glow.strokeColor = nil; node.echo.strokeColor = nil; node.glow.shadowOpacity = 0
            } else if state.style == .divideInk {
                node.outline.fillColor=NSColor(white:0.98,alpha:1).cgColor;node.outline.strokeColor=nil
                if state.wordArtRefinement>=2{
                    let pigment=state.highlight.withAlphaComponent(1),ink=brushInk(pigment)
                    node.paper.fillColor=pigment.cgColor;node.paper.strokeColor=nil;node.paper.opacity=Float(inkFocus)
                    node.outline.fillColor=(NSColor.white.blended(withFraction:inkFocus,of:ink) ?? ink).cgColor
                    let width=node.width+node.size*0.66
                    let fraction=state.wordArtRefinement>=10 ? 0.88+0.12*min(1,f*2):0.66+0.34*min(1,cueProgress*5)
                    node.paintMask.transform=CATransform3DScale(CATransform3DMakeTranslation(-width*(1-fraction)/2,0,0),fraction,1,1)
                }else if state.sceneRefinement>=9{node.paper.fillColor=nil;node.paper.strokeColor=white.withAlphaComponent(0.8*f).cgColor;node.paper.lineWidth=max(0.7,unitSize*1.5);node.paper.strokeEnd=CGFloat(progress)}
            } else if state.style == .sharks {
                let cream = white.blended(withFraction: (state.sceneRefinement>=2 ? 0.60:0.16) * inkFocus, of: color) ?? white
                node.outline.fillColor = cream.cgColor
                node.outline.strokeColor = cream.withAlphaComponent(0.35).cgColor; node.outline.lineWidth = 0.45 * u
            } else if state.style == .afterHours {
                node.outline.fillColor = white.cgColor; node.outline.strokeColor = white.withAlphaComponent(0.25).cgColor
                node.outline.lineWidth = 0.35 * u
            }
            if state.style == .blueLock && hasFixedHero {
                let active=state.hasPresentedCue && index==state.activeIndex
                let readable=state.lightBackground ? NSColor(srgbRed:0.06,green:0.12,blue:0.20,alpha:1):NSColor(white:0.98,alpha:1)
                node.outline.fillColor=(active ? (readable.blended(withFraction:0.15,of:color) ?? readable):readable).cgColor
                node.outline.strokeColor=nil
                node.glow.isHidden=true;node.echo.isHidden=true
            }
            renderLetters(node, index: index, time: t, motion: motion, color: color, white: white)
        }
        if hasFixedHero {renderBlueHero(progress:progress,motion:motion,white:white)}
        applyContextViewportAlpha()
        if state.style == .divideInk { renderBrushes(ease: ease, progress: progress) }
        legacyArtwork.frame=CGRect(origin:.zero,size:bounds.size)
        legacyArtwork.opacity=LyricBackdropArtwork.replacesLegacy(for:state.style) ? 0:1
        if legacyArtwork.opacity > 0.001 {
            decorate(time:t,motion:motion,color:color,white:white,progress:progress)
            stagecraft.update(state,bounds:bounds,time:t,delta:delta,settled:settled,motion:motion,scale:displayScale)
            encore.update(state,bounds:bounds,time:t,motion:motion,scale:displayScale)
            encore.root.isHidden = encore.root.isHidden || state.style == .divideInk && state.wordArtRefinement>=3
            wordArt.update(state,bounds:bounds,time:t,delta:delta,settled:settled,motion:motion,scale:displayScale)
        }

        for (index, node) in nodes where !selected.contains(index) && node.presence < 0.004 {
            node.root.removeFromSuperlayer(); nodes.removeValue(forKey: index)
        }
        CATransaction.commit()
    }
    private func applyContextViewportAlpha() {
        guard state.hasTypographyReference, (focusReference?.progress ?? 0) > 0 else{return}
        var groups:[Int:[(Int,Word)]]=[:]
        for (index,node) in nodes where node.root.opacity>0.001 {
            let group=hasFixedHero ? (state.style == .blueLock ? 0:index):(rowOf[index] ?? index)
            groups[group,default:[]].append((index,node))
        }
        for values in groups.values {
            if !hasFixedHero && values.contains(where:{$0.0==state.activeIndex}) {continue}
            var ink=CGRect.null
            for (_,node) in values {
                ink=ink.union(LyricContextInkBounds.transformed(node.text,ink:node.textInk,in:root))
                ink=ink.union(LyricContextInkBounds.transformed(node.fill,ink:node.textInk,in:root))
                let outline=node.outlineInk.isNull ? CGRect.null:node.outlineInk.insetBy(dx:-node.outline.lineWidth*0.5,dy:-node.outline.lineWidth*0.5)
                ink=ink.union(LyricContextInkBounds.transformed(node.outline,ink:outline,in:root))
                for letter in node.letters where !letter.root.isHidden && letter.root.opacity>0.001 {ink=ink.union(LyricContextInkBounds.transformed(letter.text,ink:letter.textInk,in:root))}
            }
            let containedFooter=state.style == .blueLock && hasFixedHero && bounds.insetBy(dx:4,dy:4).contains(ink)
            let alpha:Float=containedFooter ? 1:LyricContextInkBounds.alpha(ink,in:bounds)
            for (_,node) in values {node.root.opacity *= alpha}
        }
    }

    /// The final Blue composition uses one vector ink pass and tight backing
    /// bounds. Context and accents never delay the supplied source word.
    private struct BlueTypeRecipe {
        var x:CGFloat,width:CGFloat,scale:CGFloat,impact:CGFloat,angle:CGFloat,dominance:Double
    }
    private var blueTypeRecipe:BlueTypeRecipe {
        .init(x:0.46,width:0.70,scale:1.20,impact:0.055,angle:-0.025,dominance:0.98)
    }
    private var blueReadableInk:NSColor {
        state.lightBackground ? NSColor(srgbRed:0.06,green:0.12,blue:0.20,alpha:1):NSColor(white:0.98,alpha:1)
    }
    private var blueElectricInk:NSColor {
        let fixed=NSColor(srgbRed:0.12,green:0.65,blue:1,alpha:1)
        return fixed.blended(withFraction:0.14,of:state.highlight) ?? fixed
    }
    private func renderBlueFooter(_ node:Word,index:Int,target:CGPoint) {
        let active=state.hasPresentedCue && index==state.activeIndex
        node.position=target;node.velocity = .zero;node.root.position=target
        let entry=unit(blueContextAge/0.05)
        let page=selected.contains(index) ? 0.88+0.12*entry:0.12*max(0,1-blueContextAge/0.04)
        node.root.opacity=Float((active ? 1:0.80)*page)
        node.root.zPosition=selected.contains(index) ? 10:0
        let scale=blueFooterLayout().scale
        node.root.transform=CATransform3DMakeScale(scale,scale,1)
        node.outline.fillColor=(active ? (blueReadableInk.blended(withFraction:0.15,of:blueElectricInk) ?? blueReadableInk):blueReadableInk).cgColor
        node.outline.strokeColor=nil
    }
    private func blueHeroScale(_ node:Word,progress:Double,motion:Double,maximum:Bool=false)->CGFloat {
        let r=blueTypeRecipe
        let pulse=maximum ? CGFloat(1.6):CGFloat(sin(unit(progress)*Double.pi))*CGFloat(motion)
        return min(r.scale+r.impact*pulse,bounds.width*r.width/max(1,node.width),bounds.height*0.40/max(1,node.size*1.2))
    }
    private func blueHeroPosition(_ node:Word)->CGPoint {
        let cover=blueHeroLocalCover(node)
        let x=min(bounds.width-12-cover.width/2,max(12+cover.width/2,bounds.width*blueTypeRecipe.x))
        return CGPoint(x:x,y:min(bounds.height-8-cover.height/2,max(8+cover.height/2,fixedHeroY)))
    }
    private func blueHeroLocalCover(_ node:Word)->CGRect {
        let scale=blueHeroScale(node,progress:0,motion:1,maximum:true)
        let r=blueTypeRecipe,angle=abs(r.angle)+0.012*1.6
        let box=node.outlineInk.isNull ? CGRect(x:-node.width/2,y:-node.size/2,width:node.width,height:node.size):node.outlineInk
        let positive=CGAffineTransform(scaleX:scale,y:scale).rotated(by:angle)
        let negative=CGAffineTransform(scaleX:scale,y:scale).rotated(by:-angle)
        return box.applying(positive).union(box.applying(negative)).insetBy(dx:-max(4,nominalSize*0.025),dy:-max(4,nominalSize*0.025))
    }
    private func blueHeroCover(_ node:Word)->CGRect {
        let local=blueHeroLocalCover(node),center=blueHeroPosition(node)
        return local.offsetBy(dx:center.x,dy:center.y)
    }
    private func synchronizeBlueSatellites() {
        var wanted:[Int]=[]
        if state.hasPresentedCue {
            let offsets=[-1,1,2]
            let line=state.words[state.activeIndex].lineID
            wanted=offsets.map{state.activeIndex+$0}.filter{state.words.indices.contains($0) && state.words[$0].lineID==line}
        }
        let keep=Set(wanted)
        for (index,node) in blueSatellites where !keep.contains(index){node.root.removeFromSuperlayer();blueSatellites.removeValue(forKey:index)}
        for index in wanted {
            let node:Word
            if let existing=blueSatellites[index]{node=existing}
            else {node=Word();blueSatellites[index]=node;scaleLayer(node.root);typography.addSublayer(node.root)}
            configure(node,index:index)
        }
    }
    private var blueFooterInkBox:CGRect {
        var rect=CGRect.null
        for index in nodes.keys.sorted() {
            guard let node=nodes[index],node.root.opacity>0.015,!node.outlineInk.isNull else{continue}
            rect=rect.union(node.outline.convert(node.outlineInk,to:typography))
        }
        return rect
    }
    private func renderBlueDesign(progress:Double,motion:Double) {
        let t=unit(blueHeroAge/0.05),fade=t*t*(3-2*t),recipe=blueTypeRecipe
        let cuePresence=state.hasPresentedCue ? 1:1-restMix
        for (node,current) in [(blueHero,true),(blueOutgoing,false)] {
            guard let node else{continue}
            if current {
                node.position=blueHeroPosition(node);node.root.position=node.position
                if state.hasPresentedCue{node.cueProgress=progress}
                let scale=blueHeroScale(node,progress:node.cueProgress,motion:motion)
                let angle=recipe.angle
                node.root.transform=CATransform3DScale(CATransform3DMakeRotation(angle,0,0,1),scale,scale,1)
            }
            node.root.zPosition=current ? 102:101
            node.root.opacity=Float((current ? recipe.dominance+(1-recipe.dominance)*fade:(1-recipe.dominance)*(1-fade))*cuePresence)
            node.outline.fillColor=blueReadableInk.cgColor;node.outline.strokeColor=nil
        }
        if fade>=1{blueOutgoing?.root.removeFromSuperlayer();blueOutgoing=nil;blueOutgoingIndex = -1}
        let hero=blueHero.map{blueHeroCover($0)} ?? .null
        let footer=blueFooterInkBox
        for (index,node) in blueSatellites {
            let offset=index-state.activeIndex
            var point=CGPoint(x:bounds.width*(offset<0 ? 0.18:0.81),y:fixedHeroY+nominalSize*(offset<0 ? 0.70:offset==1 ? -0.90:-1.25))
            var scale:CGFloat=offset<0 ? 0.21:offset==1 ? 0.27:0.20
            let opacity:Float=offset<0 ? 0.25:offset==1 ? 0.44:0.27
            scale=min(scale,bounds.width*0.29/max(1,node.width),bounds.height*0.09/max(1,node.size))
            let ink=node.outlineInk.isNull ? CGRect(x:-node.width/2,y:-node.size/2,width:node.width,height:node.size):node.outlineInk
            let local=ink.applying(CGAffineTransform(scaleX:scale,y:scale))
            point.x=min(bounds.width-8-local.width/2,max(8+local.width/2,point.x))
            point.y=min(bounds.height-8-local.height/2,max(8+local.height/2,point.y))
            node.position=point;node.root.position=point;node.root.transform=CATransform3DMakeScale(scale,scale,1);node.root.zPosition=30
            let placed=local.offsetBy(dx:point.x,dy:point.y).insetBy(dx:-8,dy:-6)
            let available=state.hasPresentedCue && !placed.intersects(hero.insetBy(dx:-8,dy:-8)) && !placed.intersects(footer.insetBy(dx:-6,dy:-6))
            node.root.opacity=available ? opacity:0
            node.outline.fillColor=(blueReadableInk.blended(withFraction:0.22,of:blueElectricInk) ?? blueReadableInk).cgColor;node.outline.strokeColor=nil
        }
        let center=blueHero.map{blueHeroPosition($0)} ?? CGPoint(x:bounds.midX,y:fixedHeroY)
        let width=min(bounds.width*recipe.width,nominalSize*4.8),height=min(bounds.height*0.32,nominalSize*1.20)
        blueAccent.update(design:state.blueLockDesign,center:center,width:width,height:height,progress:progress,active:state.hasPresentedCue,color:blueElectricInk,ink:blueReadableInk,motion:motion)
    }
    private var blueArtExclusionRects:[CGRect] {
        var result:[CGRect]=[]
        for index in nodes.keys.sorted(){if let node=nodes[index],node.root.opacity>0.005,!node.outlineInk.isNull {result.append(node.outline.convert(node.outlineInk,to:typography))}}
        if let hero=blueHero,hero.root.opacity>0.005{result.append(blueHeroCover(hero))}
        if let outgoing=blueOutgoing,outgoing.root.opacity>0.005{result.append(paperBounds(outgoing))}
        for index in blueSatellites.keys.sorted(){if let node=blueSatellites[index],node.root.opacity>0.005,!node.outlineInk.isNull {result.append(node.outline.convert(node.outlineInk,to:typography))}}
        return result
    }

    private func renderBlueHero(progress:Double,motion:Double,white:NSColor){
        if state.style == .blueLock {renderBlueDesign(progress:progress,motion:motion);return}
        let t=unit(blueHeroAge/(state.style == .blueLock ? 0.05:0.07)),fade=t*t*(3-2*t),u=unitSize
        let tint=state.highlight.blended(withFraction:0.58,of:state.style == .alchemy ? NSColor(srgbRed:1,green:0.64,blue:0.30,alpha:1):NSColor(srgbRed:0.15,green:0.58,blue:1,alpha:1)) ?? white
        for(node,current)in [(blueHero,true),(blueOutgoing,false)]{
            guard let node else{continue}
            node.position=CGPoint(x:bounds.midX,y:fixedHeroY);node.root.position=node.position;node.root.zPosition=current ? 102:101
            let dominant=state.style == .blueLock ? 0.90:0
            let cuePresence = state.style == .blueLock && state.hasPresentedCue ? 1:1-restMix
            node.root.opacity=Float((current ? dominant+(1-dominant)*fade:(1-dominant)*(1-fade))*cuePresence)
            if current && state.hasPresentedCue { node.cueProgress = progress }
            let cueProgress = node.cueProgress
            let impact=state.styleRefinement>=7 ? sin(min(1,cueProgress*3) * .pi)*0.075*motion:0
            let scale=min(1.09+impact,bounds.width*0.84/max(1,node.width),bounds.height*0.40/max(1,node.size*1.2))
            node.root.transform=CATransform3DMakeScale(scale,scale,1)
            node.outline.fillColor=(state.style == .alchemy ? (white.blended(withFraction:0.30,of:tint) ?? white):white).cgColor;node.outline.strokeColor=tint.withAlphaComponent(0.9).cgColor;node.outline.lineWidth=max(0.5,1.2*u)
            if state.style == .alchemy,let box=node.charge.path?.boundingBoxOfPath{node.charge.isHidden=state.sceneRefinement<8 || !state.hasPresentedCue;node.charge.fillColor=white.cgColor;node.chargeMask.frame=CGRect(x:box.minX,y:box.minY,width:box.width*cueProgress,height:box.height);node.charge.contentsScale=cacheScale;node.chargeMask.contentsScale=cacheScale}
            node.glow.fillColor=tint.withAlphaComponent(0.6).cgColor;node.glow.position=CGPoint(x:2.5*u,y:0);node.echo.fillColor=state.primary.withAlphaComponent(0.45).cgColor;node.echo.position=CGPoint(x:-2.5*u,y:-1.5*u)
        }
        if fade>=1{blueOutgoing?.root.removeFromSuperlayer();blueOutgoing=nil;blueOutgoingIndex = -1}
    }
    private struct BlueFooterLayout {
        var scale:CGFloat
        var positions:[Int:CGPoint]
    }
    private struct BlueFooterKey:Equatable {
        var size:CGSize
        var nominal:CGFloat
        var indexes:[Int]
        var widths:[CGFloat]
    }
    private var blueFooterKey:BlueFooterKey?
    private var blueFooterCache=BlueFooterLayout(scale:0.39,positions:[:])
    private func blueFooterLayout()->BlueFooterLayout {
        let indexes=selected.sorted(),widths=indexes.map{nodes[$0]?.width ?? 0}
        let key=BlueFooterKey(size:bounds.size,nominal:nominalSize,indexes:indexes,widths:widths)
        if blueFooterKey==key{return blueFooterCache}
        let desired=min(0.41,bounds.height*0.13/max(1,nominalSize*1.2))
        let gap=nominalSize*desired*0.28
        var groups=[indexes]
        if indexes.count>4 {
            var best=1,bestWidth=CGFloat.greatestFiniteMagnitude
            for split in 1..<indexes.count {
                let left=widths.prefix(split).reduce(0,+)*desired+gap*CGFloat(max(0,split-1))
                let right=widths.dropFirst(split).reduce(0,+)*desired+gap*CGFloat(max(0,indexes.count-split-1))
                if max(left,right)<bestWidth {best=split;bestWidth=max(left,right)}
            }
            groups=[Array(indexes.prefix(best)),Array(indexes.dropFirst(best))]
        }
        let natural=groups.map{row in row.reduce(CGFloat.zero){$0+(nodes[$1]?.width ?? 0)*desired}+gap*CGFloat(max(0,row.count-1))}
        let fit=min(1,bounds.width*0.88/max(1,natural.max() ?? 1)),scale=desired*fit
        var positions:[Int:CGPoint]=[:]
        for (row,items) in groups.enumerated() {
            var x=bounds.midX-natural[row]*fit/2
            let y=bounds.height*0.25+(CGFloat(groups.count-1)/2-CGFloat(row))*nominalSize*scale*1.35
            for index in items {let width=(nodes[index]?.width ?? 0)*scale;positions[index]=CGPoint(x:x+width/2,y:y);x+=width+gap*fit}
        }
        let layout=BlueFooterLayout(scale:scale,positions:positions)
        blueFooterKey=key;blueFooterCache=layout;return layout
    }
    private func rowTargets(time: Double, motion: Double) -> [Int: CGPoint] {
        var result: [Int: CGPoint] = [:]
        if state.isUntimed {
            var y = focusY(0.76)
            for index in selected.sorted() {
                let height = nodes[index]?.height ?? nominalSize * 1.5
                result[index] = CGPoint(x: bounds.midX, y: y - height / 2)
                y -= height + nominalSize * 0.45
            }
            return result
        }
        if state.style == .spiderVerse && state.styleRefinement>=2 {
            for row in Set(nodes.keys.compactMap{rowOf[$0]}) {
                let indexes=rows[row].filter{nodes[$0] != nil},relative=Double(row)-rowPosition,focusRow=abs(relative)<0.45
                let scales=indexes.map{index in CGFloat(0.72+(nodes[index]?.rowFocus ?? 0)*0.22+(nodes[index]?.focus ?? 0)*0.10)}
                let widths=indexes.enumerated().map{(nodes[$0.element]?.width ?? 0)*scales[$0.offset]},gap=nominalSize*0.22,total=widths.reduce(0,+)+gap*CGFloat(max(0,indexes.count-1)),fit=min(1,bounds.width*0.78/max(1,total))
                var x=bounds.midX-total*fit/2
                for(slot,index)in indexes.enumerated(){result[index]=CGPoint(x:x+widths[slot]*fit/2,y:focusY(0.50)-relative*max(nominalSize*1.65,bounds.height*0.22)+(focusRow&&state.styleRefinement>=7 ? sin(time*0.5)*unitSize*motion:0));x+=(widths[slot]+gap)*fit}
            }
            return result
        }
        if state.compositionIteration>=2 && state.style == .blueLock {
            return blueFooterLayout().positions
        }
        if state.compositionIteration>=2 && state.style == .alchemy {
            let slots=[CGPoint(x:0.22,y:0.73),CGPoint(x:0.22,y:0.25),CGPoint(x:0.78,y:0.73),CGPoint(x:0.78,y:0.25)]
            for index in nodes.keys {
                if index==state.activeIndex {result[index]=CGPoint(x:bounds.midX,y:focusY(0.50));continue}
                let relative=index-state.activeIndex,slot=relative<0 ? max(0,min(1,relative+2)):max(2,min(3,relative+1)),p=slots[slot]
                let drift=state.compositionIteration>=3 ? sin(time*0.25+Double(slot))*0.012*motion:0
                result[index]=CGPoint(x:bounds.width*p.x,y:bounds.height*(p.y+drift))
            }
            return result
        }
        for row in Set(nodes.keys.compactMap { rowOf[$0] }) {
            // Naruto uses its one retained phrase-scroll state directly.
            let indexes = rows[row].filter { nodes[$0] != nil }, relative = Double(row) - (state.style == .shinobi ? narutoRowPosition:rowPosition)
            let gap = nominalSize * (state.style == .sunflower ? 0.28 : 0.32)
            func width(_ index: Int) -> CGFloat {
                let node = nodes[index]!
                switch state.style {
                case .divideInk: return node.width * CGFloat(0.98 + node.focus * 0.035)
                case .sunflower: return node.width * CGFloat(0.92 + node.rowFocus * 0.08 + node.focus * 0.025)
                case .sharks: return node.width * CGFloat(0.78 + node.rowFocus * 0.22 + node.focus * 0.035)
                case .waveform: return node.width * CGFloat(0.98 + node.focus * 0.10)
                case .punkRocker: return node.width * CGFloat(state.styleRefinement >= 2 ? 0.52 + node.rowFocus * 0.16 + node.focus * 0.52 : 0.88 + node.rowFocus * 0.12 + node.focus * 0.06)
                case .alchemy: return node.width * CGFloat(state.styleRefinement >= 2 ? 0.74 + node.rowFocus * 0.16 + node.focus * 0.20 : 0.86 + node.rowFocus * 0.14 + node.focus * 0.04)
                case .moonwalk:return node.width*CGFloat(0.82+node.rowFocus*0.16+node.focus*(state.styleRefinement>=9 ? 0.10:0.06))
                // Reserve the final cue width once; highlighting must not push
                // every neighboring word sideways on each syllable.
                case .shinobi:return node.width*1.06
                case .haikyuu:return node.width*CGFloat(0.90+node.rowFocus*0.10+node.focus*(state.compositionIteration>=3 ? 0.20:0.08))
                default: return node.width
                }
            }
            let total = indexes.reduce(0) { $0 + width($1) } + gap * CGFloat(max(0, indexes.count - 1))
            let centered = state.style.rendererIndex >= 18 || [.divideInk, .sunflower, .sharks, .afterHours, .waveform].contains(state.style)
            var x = centered ? bounds.midX - total / 2 : bounds.width * 0.20
            if state.compositionIteration>=2 && state.style == .haikyuu {x += bounds.width*(row%2==0 ? -0.075:0.075)}
            if state.compositionIteration>=2 && state.style == .shinobi {x = row%2==0 ? bounds.width*0.14:bounds.width*0.86-total}
            if state.style == .moonwalk && state.designIteration >= 5 {
                // A whole phrase glides as one unit; individual advances stay fixed.
                x += sin(time * 0.38 + Double(row) * 0.12) * 24 * unitSize * motion
            }
            let spacing = state.style == .shinobi && state.sceneRefinement>=2 ? 0.16:state.style == .punkRocker && state.styleRefinement >= 2 ? 0.23 : state.style == .simple ? (state.expandedContext ? 0.065 : 0.10 - Double(state.designIteration) * 0.003) : state.expandedContext ? 0.115 : (state.style == .sharks ? 0.18 : state.style == .afterHours ? 0.115 : 0.165)
            let center = 0.48
            for index in indexes {
                let width = width(index)
                let drift: CGFloat
                if state.style == .moonwalk {
                    drift = sin(time * 0.38) * 1.6 * unitSize * motion
                    if state.designIteration < 5 { x += sin(time * 0.38 + Double(row) * 0.25) * 2 * unitSize * motion }
                }
                else if state.style == .haikyuu {drift=sin((nodes[index]?.focus ?? 0) * .pi)*(state.compositionIteration>=3 ? 22:5)*unitSize*motion}
                else if state.style == .shinobi {drift=0}
                else if state.style == .afterHours { drift = sin(time * 2.0 + Double(index) * 0.7) * 0.85 * unitSize * motion }
                else if state.style == .sharks {
                    let column = Double(indexes.firstIndex(of: index) ?? 0) - Double(indexes.count - 1) / 2
                    drift = cos(column * 0.46) * bounds.height * 0.038
                } else if state.style == .sunflower { drift = sin(time * 0.5 + Double(index) * 0.7) * 3 * unitSize * motion }
                else { drift = 0 }
                result[index] = CGPoint(x: x + width / 2, y: focusY(center) - relative * typographySize.height * spacing + drift)
                x += width + gap
            }
        }
        return result
    }
    private func renderBrushes(ease: Double, progress: Double) {
        let visibleRows = Set(nodes.keys.compactMap { rowOf[$0] })
        for row in visibleRows {
            let items = rows[row].compactMap { nodes[$0] }
            guard let left = items.map({ $0.position.x - $0.width / 2 }).min(),
                let right = items.map({ $0.position.x + $0.width / 2 }).max(), !items.isEmpty else { continue }
            let brush = brushes[row] ?? Brush()
            if brushes[row] == nil { brushes[row] = brush; brushPresentation.insertSublayer(brush.root,at:0); scaleLayer(brush.root) }
            let height = (items.map { $0.size }.max() ?? nominalSize) * 1.55
            let width = min(bounds.width * 0.91, right - left + height * 0.95)
            if abs(brush.width - width) > 1 || abs(brush.height - height) > 1 || brush.version != state.designIteration+state.sceneRefinement*10 {
                brush.width = width; brush.height = height; brush.version = state.designIteration+state.sceneRefinement*10
                brush.paint.bounds = CGRect(x: 0, y: 0, width: width, height: height)
                brush.paint.anchorPoint = .zero
                brush.paint.position = CGPoint(x: -width / 2, y: -height / 2)
                let shape = state.style == .sunflower ? paperRect(width: width, height: height, seed: row) : brushPath(width: width, height: height, seed: row)
                var paintOrigin = CGAffineTransform(translationX: width / 2, y: height / 2)
                brush.base.path = shape; brush.paint.path = shape.copy(using: &paintOrigin)
                brush.offset.path = shape; brush.border.path = shape
                let dots = CGMutablePath()
                if state.style == .sunflower {
                    for column in 0..<13 { for line in 0..<4 {
                        let x = -width * 0.46 + CGFloat(column) * height * 0.10
                        let y = -height * 0.38 + CGFloat(line) * height * 0.10
                        dots.addEllipse(in: CGRect(x: x, y: y, width: height * 0.018, height: height * 0.018))
                    } }
                }
                if state.style == .divideInk && state.designIteration >= 2 {
                    for i in 0..<72 {
                        let x = (seed(row * 43 + i) - 0.5) * width * 0.95
                        let y = (seed(row * 19 + i + 7) - 0.5) * height * 0.78
                        let radius = height * (0.004 + seed(i + 3) * 0.012)
                        dots.addEllipse(in: CGRect(x: x, y: y, width: radius * 1.8, height: radius * 0.55))
                    }
                }
                brush.dots.path = dots
                let grain = CGMutablePath()
                if state.style == .divideInk && state.designIteration >= 4 {
                    for i in 0..<20 {
                        let y = (CGFloat(i) / 19 - 0.5) * height * 0.85
                        grain.move(to: CGPoint(x: -width * 0.47 + seed(i) * height * 0.12, y: y))
                        grain.addCurve(to: CGPoint(x: width * 0.47 - seed(i + 44) * height * 0.18, y: y + height * 0.015),
                            control1: CGPoint(x: -width * 0.15, y: y - height * 0.025), control2: CGPoint(x: width * 0.21, y: y + height * 0.025))
                    }
                }
                brush.border.path = grain
            }
            let fraction: Double
            if row < activeRow { fraction = 1 }
            else if row > activeRow { fraction = 0 }
            else { fraction = (Double(rows[row].firstIndex(of: state.activeIndex) ?? 0) + progress) / Double(max(1, rows[row].count)) }
            brush.reveal += (fraction - brush.reveal) * ease
            brush.root.position = CGPoint(x: (left + right) / 2, y: items.reduce(0) { $0 + $1.position.y } / CGFloat(items.count))
            brush.root.opacity = Float(items.map { Double($0.root.opacity) }.max() ?? 0)
            if state.style == .sunflower {
                let gold = NSColor(srgbRed: 0.98, green: 0.76, blue: 0.12, alpha: 1)
                let paper = state.highlight.blended(withFraction: 0.62, of: gold) ?? gold
                brush.base.fillColor = paper.cgColor
                brush.paint.fillColor = (paper.blended(withFraction: 0.14, of: .white) ?? paper).cgColor
                brush.offset.fillColor = state.primary.withAlphaComponent(0.75).cgColor
                brush.offset.position = CGPoint(x: 5 * unitSize, y: -4 * unitSize)
                brush.border.fillColor = nil; brush.border.strokeColor = NSColor.black.withAlphaComponent(0.85).cgColor; brush.border.lineWidth = 2 * unitSize
                brush.dots.fillColor = NSColor.black.withAlphaComponent(0.16).cgColor
                brush.root.transform = CATransform3DMakeRotation((Double(seed(row)) - 0.5) * 0.035, 0, 0, 1)
            } else {
                brush.base.fillColor = NSColor(white: 0.015, alpha: 0.94).cgColor
                brush.paint.fillColor = (state.highlight.blended(withFraction:state.sceneRefinement>=3 ? 0.97:0.74,of:.black) ?? .black).cgColor
                brush.offset.fillColor = nil; brush.border.fillColor = nil
                brush.border.strokeColor = NSColor.white.withAlphaComponent(state.designIteration >= 5 ? 0.08 : 0.045).cgColor
                brush.border.lineWidth = max(0.45, unitSize * 0.65)
                brush.dots.fillColor = state.primary.blended(withFraction: 0.35, of: .white)?.withAlphaComponent(0.10).cgColor
            }
            brush.revealMask.frame = CGRect(x: 0, y: 0, width: width, height: height)
            let reveal = CGMutablePath(), fiberCount = state.designIteration >= 3 ? 28 : 1
            for fiber in 0..<fiberCount {
                let y = CGFloat(fiber) / CGFloat(fiberCount) * height
                let drag = state.designIteration >= 3 ? (seed(row * 89 + fiber) - 0.5) * height * (state.designIteration >= 5 ? 0.30 : 0.16) : 0
                let length = min(width, max(0, width * brush.reveal + drag * sin(brush.reveal * .pi)))
                reveal.addRect(CGRect(x: 0, y: y, width: length, height: height / CGFloat(fiberCount) + 0.3))
            }
            brush.revealMask.path = reveal
        }
        for (row, brush) in brushes where !visibleRows.contains(row) {
            brush.root.removeFromSuperlayer(); brushes.removeValue(forKey: row)
        }
    }
    private func brushPath(width: CGFloat, height: CGFloat, seed value: Int) -> CGPath {
        let path = CGMutablePath(), half = width / 2
        path.move(to: CGPoint(x: -half + height * 0.20, y: -height * 0.40))
        for i in 0...20 {
            let p = CGFloat(i) / 20
            path.addLine(to: CGPoint(x: -half + p * width, y: -height * (0.43 + seed(value * 71 + i) * 0.08) * (state.designIteration >= 3 ? 0.82 + sin(p * .pi) * 0.18 : 1)))
        }
        path.addLine(to: CGPoint(x: half - height * 0.08, y: height * 0.42))
        for i in (0...20).reversed() {
            let p = CGFloat(i) / 20
            path.addLine(to: CGPoint(x: -half + p * width, y: height * (0.42 + seed(value * 53 + i) * 0.08) * (state.designIteration >= 3 ? 0.82 + sin(p * .pi) * 0.18 : 1)))
        }
        path.closeSubpath()
        let bristles=state.sceneRefinement>=4 ? 72:34
        for i in 0..<bristles {
            let y = (CGFloat(i) / CGFloat(bristles-1) - 0.5) * height * 0.94
            let length = height * (0.12 + seed(value * 191 + i) * 0.55)
            let thickness = height * (0.006 + seed(value * 97 + i) * 0.012)
            path.addRect(CGRect(x: -half - length * 0.5, y: y, width: length, height: thickness))
            path.addRect(CGRect(x: half - length * 0.55, y: y + thickness, width: length, height: thickness))
        }
        let voids = CGMutablePath()
        for i in 0..<20 {
            let side: CGFloat = i % 2 == 0 ? -1 : 1
            let length = height * (0.18 + seed(value * 17 + i) * 0.48)
            voids.addRect(CGRect(x: side * half - (side > 0 ? length * 0.65 : length * 0.35),
                y: (seed(value * 31 + i) - 0.5) * height * 0.86, width: length, height: max(0.55, height * 0.009)))
        }
        return path.normalized(using: .winding).subtracting(voids)
    }
    private func renderLetters(_ node: Word, index: Int, time: Double, motion: Double, color: NSColor, white: NSColor) {
        let f = node.focus, inkFocus = node.cueEmphasis
        let paper = state.primary.blended(withFraction: 0.78, of: .white) ?? .white
        if node.letters.isEmpty && state.style == .sunflower {
            node.paper.fillColor = paper.cgColor; node.text.foregroundColor = darkInk(paper).cgColor
        }
        var x = -node.width / 2
        for (offset, letter) in node.letters.enumerated() {
            let center = x + letter.advance / 2
            if state.style == .punkRocker {
                let choices = [NSColor(srgbRed: 0.95, green: 0.76, blue: 0.16, alpha: 1), NSColor(srgbRed: 0.82, green: 0.16, blue: 0.18, alpha: 1), NSColor(srgbRed: 0.12, green: 0.59, blue: 0.69, alpha: 1), NSColor(white: 0.06, alpha: 1)]
                let base = state.designIteration >= 3 ? choices[(index + offset) % choices.count] : NSColor(srgbRed: 0.93, green: 0.85, blue: 0.67, alpha: 1)
                letter.paper.isHidden = false; letter.paper.fillColor = base.cgColor
                letter.paper.strokeColor = NSColor.black.withAlphaComponent(0.5).cgColor; letter.paper.lineWidth = 0.8 * unitSize
                letter.paper.shadowColor = NSColor.black.cgColor; letter.paper.shadowOpacity = state.designIteration >= 4 ? 0.35 : 0
                letter.paper.shadowRadius = 2 * unitSize; letter.paper.shadowOffset = CGSize(width: 1, height: -3)
                letter.grain.isHidden = state.designIteration < 4; letter.grain.strokeColor = darkInk(base).withAlphaComponent(0.19).cgColor
                letter.text.foregroundColor = darkInk(base).cgColor
                let sway = sin(time * 0.8 + Double(offset) * 0.7) * 0.025 * motion
                let angle = (Double(seed(index * 31 + offset)) - 0.5) * (state.designIteration >= 2 ? 0.18 : 0.06) + sway
                let stagger = state.styleRefinement >= 8 ? sin(min(1, node.cueProgress * 2.8 + Double(offset) * 0.05) * .pi) * f * motion : 0
                let lift = state.styleRefinement >= 3 ? node.size * (letter.heightFactor - 1) * 0.16 : 0
                letter.root.position = CGPoint(x: center, y: lift + (seed(index + offset) - 0.5) * node.size * (state.styleRefinement >= 3 ? 0.24 : 0.12) + stagger * node.size * 0.08)
                letter.root.opacity = Float(state.styleRefinement >= 8 ? 0.85 + node.rowFocus * 0.15 : 1)
                letter.root.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
                letter.root.transform = CATransform3DScale(letter.root.transform, 1 + f * 0.035, 1 + f * 0.035 + stagger * 0.08, 1)
            } else if state.style == .divideInk {
                letter.paper.isHidden=true
                let ink=state.wordArtRefinement>=2 ? brushInk(state.highlight):NSColor(white:0.98,alpha:1)
                letter.text.foregroundColor=(NSColor(white:0.98,alpha:1).blended(withFraction:state.wordArtRefinement>=2 ? inkFocus:0,of:ink) ?? ink).cgColor
                letter.grain.isHidden=state.sceneRefinement<4;letter.grain.strokeColor=NSColor.black.withAlphaComponent(0.12).cgColor
                letter.root.position=CGPoint(x:center,y:(seed(index*31+offset)-0.5)*node.size*0.065)
                letter.root.transform=CATransform3DMakeRotation((seed(index*71+offset)-0.5)*0.075,0,0,1)
            } else if state.style == .sunflower {
                let base = (index + offset) % 4 == 0 ? color : paper
                let tint = base.blended(withFraction: f * 0.35, of: color) ?? base
                letter.paper.isHidden = false; letter.paper.fillColor = tint.cgColor
                letter.paper.strokeColor = NSColor.black.withAlphaComponent(0.10).cgColor; letter.paper.lineWidth = unitSize * 0.7
                letter.paper.shadowColor = NSColor.black.cgColor; letter.paper.shadowOpacity = 0.24
                letter.paper.shadowRadius = 3 * unitSize; letter.paper.shadowOffset = CGSize(width: 1, height: -3)
                letter.text.foregroundColor = darkInk(tint).cgColor
                let angle = (Double(seed(index * 31 + offset)) - 0.5) * 0.10 + sin(time * 0.7 + Double(offset)) * 0.01 * motion
                letter.root.position = CGPoint(x: center, y: (seed(index + offset) - 0.5) * node.size * 0.13)
                letter.root.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
            } else {
                letter.paper.isHidden = true; letter.text.foregroundColor = (white.blended(withFraction: 1 - f, of: color) ?? white).cgColor
                let phase = (node.position.x + center) / max(1, bounds.width) * 12 - time * 1.7
                let amplitude = bounds.height * (0.006 + energy * 0.024 + beat * 0.010) * motion
                letter.root.position = CGPoint(x: center, y: sin(phase) * amplitude)
                let angle = cos(phase) * (0.018 + energy * 0.055) * motion
                letter.root.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
                letter.root.transform = CATransform3DScale(letter.root.transform, 1 + f * 0.06, 1 + f * 0.06, 1)
            }
            x += letter.advance
        }
    }
    private func decorate(time: Double, motion: Double, color: NSColor, white: NSColor, progress: Double) {
        let w = bounds.width, h = bounds.height, u = unitSize
        [stroke, accent, detail].forEach { $0.isHidden = true; $0.shadowOpacity = 0; $0.fillColor = nil; $0.opacity = 1 }
        guard !state.isUntimed else { return }
        stroke.strokeColor = color.cgColor; accent.strokeColor = color.cgColor; detail.strokeColor = white.withAlphaComponent(0.65).cgColor
        stroke.lineWidth = 2.4 * u; accent.lineWidth = 1.3 * u; detail.lineWidth = 1.2 * u
        if state.compositionIteration>=3 && state.style == .blueLock {
            let key="\(bounds.size)|\(u)"
            if blueDecorKey != key {
                blueDecorKey=key;blueDecorAssigned=false;blueDecorBuilds+=1
                bluePitch=LyricBackdropArtwork.soccerPitchPath(in:CGRect(x:w*0.15,y:h*0.17,width:w*0.70,height:h*0.17))
                let score=CGMutablePath()
                for i in 0..<8 {score.addRect(CGRect(x:w*(0.34+Double(i)*0.042),y:h*0.77,width:w*0.025,height:3*u))}
                blueScore=score
                let line=CGMutablePath();line.move(to:CGPoint(x:w*0.34,y:h*0.755));line.addLine(to:CGPoint(x:w*0.66,y:h*0.755));blueProgress=line
            }
            if !blueDecorAssigned {stroke.path=bluePitch;detail.path=blueScore;accent.path=blueProgress;blueDecorAssigned=true}
            stroke.isHidden=false;stroke.opacity=0.32;stroke.lineWidth=1.3*u
            detail.isHidden=false;detail.fillColor=color.withAlphaComponent(0.45).cgColor;detail.strokeColor=nil
            accent.isHidden=false;accent.opacity=0.9;accent.strokeEnd=CGFloat(unit(progress))
            return
        }
        if state.compositionIteration>=3 && state.style == .spiderVerse {
            let gutters=CGMutablePath();gutters.move(to:CGPoint(x:w*0.10,y:h*0.39));gutters.addLine(to:CGPoint(x:w*0.90,y:h*0.39));gutters.move(to:CGPoint(x:w*0.5,y:h*0.09));gutters.addLine(to:CGPoint(x:w*0.5,y:h*0.36))
            stroke.path=gutters;stroke.isHidden=false;stroke.opacity=0.35;stroke.lineWidth=2*u
            let zip=CGMutablePath();zip.move(to:CGPoint(x:w*0.73,y:h*0.29));zip.addQuadCurve(to:CGPoint(x:w*0.50,y:h*0.61),control:CGPoint(x:w*0.84,y:h*0.80))
            accent.path=zip;accent.isHidden=false;accent.opacity=0.55;accent.strokeEnd=CGFloat(0.15+progress*0.85);accent.lineWidth=1.2*u
            return
        }
        if state.compositionIteration>=3 && state.style == .alchemy {
            let radius=min(w*0.27,h*0.30),center=CGPoint(x:w*0.5,y:h*0.5),seal=CGMutablePath()
            for i in 0..<4 {let a=Double(i)/4 * .pi*2;seal.move(to:CGPoint(x:center.x+cos(a+0.10)*radius,y:center.y+sin(a+0.10)*radius));seal.addArc(center:center,radius:radius,startAngle:a+0.10,endAngle:a+0.75,clockwise:false)}
            stroke.path=seal;stroke.isHidden=false;stroke.opacity=0.24;stroke.lineWidth=1.4*u
            let charge=CGMutablePath();charge.addArc(center:center,radius:radius*0.92,startAngle:0,endAngle:max(0.01,progress) * .pi * 2,clockwise:false)
            accent.path=charge;accent.isHidden=false;accent.opacity=0.45;accent.lineWidth=2*u
            return
        }
        if state.compositionIteration>=3 && [.haikyuu,.shinobi].contains(state.style) {
            let marks=CGMutablePath()
            if state.style == .haikyuu {for i in 0..<3 {let y=h*(0.25+Double(i)*0.23);marks.move(to:CGPoint(x:w*0.13,y:y));marks.addLine(to:CGPoint(x:w*0.87,y:y));marks.move(to:CGPoint(x:w*0.5,y:y-6*u));marks.addLine(to:CGPoint(x:w*0.5,y:y+6*u))}}
            else {for i in 0..<3 {let y=h*(0.26+Double(i)*0.23);marks.move(to:CGPoint(x:w*0.13,y:y));marks.addQuadCurve(to:CGPoint(x:w*0.87,y:y+4*u),control:CGPoint(x:w*0.47,y:y-5*u))}}
            stroke.path=marks;stroke.isHidden=false;stroke.opacity=0.18;stroke.lineWidth=(state.style == .shinobi ? 4:1)*u
            if state.hasPresentedCue, let active=nodes[state.activeIndex] {
                let scale=CGFloat(state.style == .haikyuu ? 1+active.focus*0.20:1+active.focus*0.18),half=active.width*scale*0.5,y=active.position.y-active.size*scale*0.58
                let focus=CGMutablePath();focus.move(to:CGPoint(x:active.position.x-half,y:y));focus.addLine(to:CGPoint(x:active.position.x-half+half*2*progress,y:y))
                accent.path=focus;accent.isHidden=false;accent.strokeColor=color.cgColor;accent.opacity=Float(active.focus*0.9);accent.lineWidth=(state.style == .shinobi ? 5:2)*u
                if state.style == .haikyuu {detail.path=CGPath(ellipseIn:CGRect(x:active.position.x-half+half*2*progress-4*u,y:y-4*u,width:8*u,height:8*u),transform:nil);detail.isHidden=false;detail.fillColor=color.cgColor;detail.strokeColor=white.cgColor;detail.lineWidth=0.5*u;detail.opacity=Float(active.focus)}
            }
        }
        if state.style.hasExpressiveRefinement && state.styleRefinement >= 6 {
            guard state.hasPresentedCue, let active = nodes[state.activeIndex] else { return }
            let center = active.position, half = min(w * 0.32, active.width * 0.55), y = center.y - active.size * 0.68
            let line = CGMutablePath()
            if state.style == .blueLock {
                for side in [-1.0, 1.0] { for i in 0..<4 {
                    let x = center.x + side * (half + CGFloat(i) * 9 * u)
                    line.move(to:CGPoint(x:x,y:center.y-active.size*0.3));line.addLine(to:CGPoint(x:x+side*18*u,y:center.y+active.size*0.35))
                } }
                stroke.strokeColor = NSColor(srgbRed:0.15,green:0.70,blue:1,alpha:1).cgColor
            } else if state.style == .alchemy {
                line.move(to:CGPoint(x:center.x-half,y:y));line.addLine(to:CGPoint(x:center.x+half,y:y))
                for side in [-1.0, 1.0] { let x=center.x+side*half;line.move(to:CGPoint(x:x,y:y-6*u));line.addLine(to:CGPoint(x:x+side*9*u,y:y));line.addLine(to:CGPoint(x:x,y:y+6*u)) }
            } else if state.style == .punkRocker {
                line.move(to:CGPoint(x:center.x-half,y:y));line.addLine(to:CGPoint(x:center.x+half*0.8,y:y+5*u));line.addLine(to:CGPoint(x:center.x+half*0.2,y:y-2*u))
                stroke.lineWidth = 5*u
            } else {
                for i in 0..<9 { let x=center.x-half+CGFloat(i)*half*0.25;line.addEllipse(in:CGRect(x:x,y:y,width:2*u,height:2*u)) }
            }
            stroke.path=line;stroke.isHidden=false;stroke.opacity=0.55
            if state.styleRefinement >= 9 {
                let wipe=CGMutablePath();wipe.move(to:CGPoint(x:center.x-half,y:y-8*u));wipe.addLine(to:CGPoint(x:center.x-half+half*2*progress,y:y-8*u))
                accent.path=wipe;accent.isHidden=false;accent.strokeColor=color.cgColor;accent.lineWidth=2*u;accent.opacity=0.9
            }
            if state.styleRefinement >= 10 {
                let sparks=CGMutablePath()
                for side in [-1.0,1.0] { let x=center.x+side*(half+15*u);sparks.move(to:CGPoint(x:x,y:center.y+active.size*0.55));sparks.addLine(to:CGPoint(x:x+side*8*u,y:center.y+active.size*0.55+8*u));sparks.move(to:CGPoint(x:x-3*u,y:center.y+active.size*0.55+9*u));sparks.addLine(to:CGPoint(x:x+side*2*u,y:center.y+active.size*0.55+18*u)) }
                detail.path=sparks;detail.isHidden=false;detail.opacity=0.65
            }
            return
        }
        if state.style == .divideInk {
            if state.wordArtRefinement>=3{return}
            let marks = CGMutablePath(), center = CGPoint(x: w * 0.71, y: h * 0.48), radius = min(w * 0.16, h * 0.24)
            marks.addArc(center: center, radius: radius, startAngle: 0.12, endAngle: 4.8, clockwise: false)
            marks.move(to: CGPoint(x: w * 0.28, y: h * 0.30)); marks.addLine(to: CGPoint(x: w * 0.31, y: h * 0.68))
            stroke.path = marks; stroke.isHidden = false; stroke.strokeColor = state.primary.cgColor
            stroke.opacity = 0.11; stroke.lineWidth = 18 * u
            let bristles = CGMutablePath()
            for i in 0..<9 {
                let x = w * 0.29 + CGFloat(i - 4) * 2.1 * u
                bristles.move(to: CGPoint(x: x, y: h * 0.31 + seed(i + 72) * 15 * u))
                bristles.addLine(to: CGPoint(x: x + 4 * u, y: h * 0.67 - seed(i + 98) * 14 * u))
            }
            detail.path = bristles; detail.isHidden = false; detail.opacity = 0.08; detail.lineWidth = 0.8 * u
        } else if state.style == .sunflower {
            let grid = CGMutablePath(), windows = CGMutablePath()
            for i in -4...4 {
                grid.move(to: CGPoint(x: w * (0.5 + Double(i) * 0.088), y: h * 0.27))
                grid.addLine(to: CGPoint(x: w * (0.5 + Double(i) * 0.032), y: h * 0.70))
            }
            for row in 0...8 {
                let p = Double(row) / 8, y = h * (0.27 + (1 - pow(1 - p, 1.5)) * 0.43)
                let half = w * (0.352 - p * 0.224)
                grid.move(to: CGPoint(x: w * 0.5 - half, y: y)); grid.addLine(to: CGPoint(x: w * 0.5 + half, y: y))
                if row < 8 { for column in -4...3 where seed(row * 31 + column) > 0.26 {
                    let x = w * (0.5 + (Double(column) + 0.5) * (0.085 - p * 0.052))
                    windows.addRect(CGRect(x: x - w * (0.012 - p * 0.006), y: y + h * 0.006,
                        width: w * (0.024 - p * 0.012), height: h * (0.014 - p * 0.005)))
                } }
            }
            stroke.path = grid; stroke.isHidden = false; stroke.strokeColor = state.primary.cgColor; stroke.opacity = 0.15; stroke.lineWidth = 1.2 * u
            detail.path = windows; detail.isHidden = false; detail.strokeColor = nil; detail.fillColor = white.withAlphaComponent(0.075).cgColor
            if state.hasPresentedCue, let active = nodes[state.activeIndex] {
                let x = active.position.x, y = active.position.y - active.size * 0.55
                let underline = CGMutablePath(); underline.move(to: CGPoint(x: x - active.width / 2, y: y))
                underline.addLine(to: CGPoint(x: x - active.width / 2 + active.width * progress, y: y))
                accent.path = underline; accent.isHidden = false; accent.strokeColor = color.cgColor; accent.lineWidth = 3 * u; accent.opacity = 0.8
            }
        } else if state.style == .spiderVerse {
            let web = CGMutablePath(), origin = CGPoint(x: w * 0.18, y: h * 0.70)
            for i in 0...4 {
                let a = Double(i) * .pi / 8
                web.move(to: origin); web.addLine(to: CGPoint(x: origin.x + cos(a) * w * 0.19, y: origin.y - sin(a) * h * 0.30))
            }
            for ring in 1...4 {
                let r = Double(ring) / 4
                web.move(to: CGPoint(x: origin.x + w * 0.19 * r, y: origin.y))
                web.addCurve(to: CGPoint(x: origin.x, y: origin.y - h * 0.30 * r),
                    control1: CGPoint(x: origin.x + w * 0.12 * r, y: origin.y - h * 0.04 * r),
                    control2: CGPoint(x: origin.x + w * 0.025 * r, y: origin.y - h * 0.20 * r))
            }
            stroke.path = web; stroke.isHidden = false; stroke.opacity = 0.32; stroke.lineWidth = 1.4 * u
            let swing = CGMutablePath(), end = CGPoint(x: w * (0.76 + sin(time * 0.45) * 0.027 * motion), y: h * 0.32)
            swing.move(to: CGPoint(x: w * 0.81, y: h * 0.70))
            swing.addQuadCurve(to: end, control: CGPoint(x: w * 0.77, y: h * 0.47))
            swing.addEllipse(in: CGRect(x: end.x - 5 * u, y: end.y - 8 * u, width: 10 * u, height: 16 * u))
            accent.path = swing; accent.isHidden = false; accent.opacity = 0.55
            let speed = CGMutablePath()
            for i in 0..<7 {
                let x = w * (0.19 + seed(i + 700) * 0.64), y = h * (i % 2 == 0 ? 0.28 : 0.68)
                speed.move(to: CGPoint(x: x, y: y)); speed.addLine(to: CGPoint(x: x + (22 + seed(i) * 40) * u, y: y + 8 * u))
            }
            detail.path = speed; detail.isHidden = false; detail.opacity = 0.32; detail.lineWidth = 2.4 * u
        } else if state.style == .sharks {
            let center = CGPoint(x: w * 0.5, y: h * 0.50), radius = min(w * 0.18, h * 0.245)
            let phase = time * 0.045 * motion, rings = CGMutablePath(), teeth = CGMutablePath()
            for i in 0..<8 {
                let start = Double(i) * .pi / 4 + phase
                rings.addArc(center: center, radius: radius, startAngle: start, endAngle: start + .pi * 0.19, clockwise: false)
            }
            for i in 0..<18 {
                let a = Double(i) / 18 * .pi * 2 + phase, d = i % 2 == 0 ? 1.0 : -1.0
                let inner = radius * (1 - 0.18 * d), outer = radius * (1 + 0.055 * d)
                teeth.move(to: CGPoint(x: center.x + cos(a - 0.055) * outer, y: center.y + sin(a - 0.055) * outer))
                teeth.addLine(to: CGPoint(x: center.x + cos(a) * inner, y: center.y + sin(a) * inner))
                teeth.addLine(to: CGPoint(x: center.x + cos(a + 0.055) * outer, y: center.y + sin(a + 0.055) * outer)); teeth.closeSubpath()
            }
            stroke.path = rings; stroke.isHidden = false; stroke.strokeColor = state.primary.cgColor; stroke.lineWidth = 2 * u; stroke.opacity = 0.35
            accent.path = teeth; accent.isHidden = false; accent.fillColor = state.primary.withAlphaComponent(0.28).cgColor
            accent.strokeColor = state.primary.withAlphaComponent(0.5).cgColor; accent.lineWidth = 0.7 * u
            let diamonds = CGMutablePath()
            for side in [-1.0, 1.0] {
                let x = center.x + side * radius * 1.30, y = center.y + sin(phase) * 10 * u
                diamonds.move(to: CGPoint(x: x, y: y + 9 * u)); diamonds.addLine(to: CGPoint(x: x + 5 * u, y: y))
                diamonds.addLine(to: CGPoint(x: x, y: y - 9 * u)); diamonds.addLine(to: CGPoint(x: x - 5 * u, y: y)); diamonds.closeSubpath()
            }
            detail.path = diamonds; detail.isHidden = false; detail.opacity = 0.5
        } else if state.style == .afterHours {
            let pencil = CGMutablePath()
            for i in 0..<5 {
                let x = w * (0.24 + Double(i) * 0.13), y = h * (i % 2 == 0 ? 0.30 : 0.68)
                let tilt = sin(time * 0.3 + Double(i)) * 1.5 * u * motion
                pencil.move(to: CGPoint(x: x - 13 * u, y: y - 9 * u + tilt)); pencil.addLine(to: CGPoint(x: x + 12 * u, y: y + 8 * u))
                pencil.move(to: CGPoint(x: x - 3 * u, y: y - 17 * u)); pencil.addLine(to: CGPoint(x: x + 3 * u, y: y + 17 * u + tilt))
            }
            stroke.path = pencil; stroke.isHidden = false; stroke.strokeColor = state.primary.cgColor; stroke.lineWidth = 2 * u; stroke.opacity = 0.44
            let contour = CGMutablePath()
            contour.move(to: CGPoint(x: w * 0.16, y: h * 0.38))
            contour.addCurve(to: CGPoint(x: w * 0.84, y: h * 0.32), control1: CGPoint(x: w * 0.35, y: h * 0.23), control2: CGPoint(x: w * 0.57, y: h * 0.40))
            contour.move(to: CGPoint(x: w * 0.21, y: h * 0.65))
            contour.addCurve(to: CGPoint(x: w * 0.79, y: h * 0.68), control1: CGPoint(x: w * 0.42, y: h * 0.73), control2: CGPoint(x: w * 0.60, y: h * 0.61))
            accent.path = contour; accent.isHidden = false; accent.opacity = 0.22; accent.lineWidth = 1.4 * u
            let scuffs = CGMutablePath()
            for i in 0..<13 {
                let x = w * (0.19 + seed(i + 4) * 0.62), y = h * (0.26 + seed(i + 44) * 0.04)
                scuffs.move(to: CGPoint(x: x, y: y)); scuffs.addLine(to: CGPoint(x: x + 8 * u, y: y + 4 * u))
            }
            detail.path = scuffs; detail.isHidden = false; detail.opacity = 0.22
        } else if state.style == .stackedType {
            let path = CGMutablePath(); path.move(to: CGPoint(x: w * 0.17, y: h * 0.28)); path.addLine(to: CGPoint(x: w * 0.17, y: h * 0.69))
            stroke.path = path; stroke.isHidden = false; stroke.opacity = 0.80; stroke.lineWidth = 7 * u
            let mark = CGMutablePath(); mark.move(to: CGPoint(x: w * 0.17 - 8 * u, y: h * 0.48)); mark.addLine(to: CGPoint(x: w * 0.17 + 19 * u, y: h * 0.48))
            accent.path = mark; accent.isHidden = false; accent.lineWidth = 3 * u
        } else if state.style == .waveform {
            let path = CGMutablePath()
            for i in 0...140 {
                let x = w * (0.15 + Double(i) / 140 * 0.70)
                let phase = Double(i) / 140 * 12 - time * 1.7
                let envelope = sin(Double(i) / 140 * .pi)
                let y = h * 0.42 + sin(phase) * h * (0.009 + energy * 0.022 + beat * 0.008) * envelope * motion
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            stroke.path = path; stroke.isHidden = false; stroke.opacity = 0.60
        } else if state.style == .simple {
            let path = CGMutablePath(), x = w * 0.165
            path.move(to: CGPoint(x: x, y: h * 0.33)); path.addLine(to: CGPoint(x: x, y: h * 0.63))
            stroke.path = path; stroke.isHidden = false; stroke.lineWidth = u; stroke.opacity = 0.15
            let mark = CGMutablePath(); mark.move(to: CGPoint(x: x - 3 * u, y: h * 0.48)); mark.addLine(to: CGPoint(x: x + 3 * u, y: h * 0.48))
            accent.path = mark; accent.isHidden = false; accent.opacity = 0.55; accent.lineWidth = 2 * u
        }
    }
    private func move(_ node: Word, to target: CGPoint, delta: Double) {
        let omega = state.style == .shinobi ? 18.0:10.0, decay = exp(-omega * delta)
        func axis(_ value: CGFloat, _ velocity: CGFloat, _ target: CGFloat) -> (CGFloat, CGFloat) {
            let difference = Double(value - target), step = (Double(velocity) + omega * difference) * delta
            return (target + CGFloat((difference + step) * decay), CGFloat((Double(velocity) - omega * step) * decay))
        }
        let x = axis(node.position.x, node.velocity.x, target.x), y = axis(node.position.y, node.velocity.y, target.y)
        node.position = CGPoint(x: x.0, y: y.0); node.velocity = CGPoint(x: x.1, y: y.1)
    }
    private func glyphPath(_ text:String,font:NSFont)->CGPath {
        let originalFill = [.shinobi,.blueLock,.haikyuu,.moonwalk,.sunflower,.divideInk,.punkRocker].contains(state.style)
        let key="\(originalFill ? "originalFill" : "normalized")|\(font.fontName)|\(font.pointSize)|\(tracking)|\(text)"
        if let cached=glyphPaths[key]{glyphPathHits+=1;return cached}
        glyphPathBuilds+=1
        let string = NSAttributedString(string: text, attributes: [.font: font, .kern: font.pointSize * (tracking == 0 ? -0.02 : tracking)])
        let line = CTLineCreateWithAttributedString(string), path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let count = CTRunGetGlyphCount(run), attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = attributes[kCTFontAttributeName] as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: count), positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &positions)
            for i in 0..<count {
                if let glyph = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) {
                    let move = CGAffineTransform(translationX: positions[i].x, y: positions[i].y)
                    path.addPath(glyph, transform: move)
                }
            }
        }
        guard !path.isEmpty else { return path }
        let box = path.boundingBoxOfPath
        var move = CGAffineTransform(translationX: -box.midX, y: -box.midY)
        let centered = path.copy(using:&move) ?? path
        // Fill-only scenes use CoreText's original nonzero font contours.
        // Union-normalizing those contours only adds edge antialiasing work;
        // scenes with outline strokes retain their normalized union geometry.
        // The cache namespaces keep the two exact curve representations apart.
        let result: CGPath
        if originalFill { result = centered; originalFillGlyphBuilds += 1; if state.style == .shinobi { narutoOriginalGlyphBuilds += 1 } }
        else { result = centered.normalized(using:.winding) }
        if glyphPaths.count>=256{glyphPaths.removeAll(keepingCapacity:true)};glyphPaths[key]=result
        return result
    }
    private func paperRect(width: CGFloat, height: CGFloat, seed: Int) -> CGPath {
        let path = CGMutablePath(), wobble = min(width, height) * 0.035 * self.seed(seed)
        if state.style == .punkRocker && state.designIteration >= 4 {
            let cuts = state.styleRefinement >= 4 ? 12 : 6
            for i in 0...cuts {
                let x = -width / 2 + CGFloat(i) / CGFloat(cuts) * width
                let y = -height / 2 + self.seed(seed * 17 + i) * height * (state.styleRefinement >= 4 ? 0.065 : 0.035)
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            for i in (0...cuts).reversed() {
                path.addLine(to: CGPoint(x: -width / 2 + CGFloat(i) / CGFloat(cuts) * width,
                    y: height / 2 - self.seed(seed * 31 + i) * height * 0.035))
            }
            path.closeSubpath(); return path
        }
        path.move(to: CGPoint(x: -width / 2, y: -height / 2 + wobble))
        path.addLine(to: CGPoint(x: width / 2 - wobble, y: -height / 2))
        path.addLine(to: CGPoint(x: width / 2, y: height / 2 - wobble))
        path.addLine(to: CGPoint(x: -width / 2 + wobble, y: height / 2)); path.closeSubpath()
        return path
    }
    private func darkInk(_ color: NSColor) -> NSColor {
        guard let rgb = color.usingColorSpace(.sRGB) else { return .black }
        return rgb.redComponent * 0.2126 + rgb.greenComponent * 0.7152 + rgb.blueComponent * 0.0722 > 0.5 ? .black : .white
    }
    private func brushInk(_ color:NSColor)->NSColor{
        guard let rgb=color.usingColorSpace(.sRGB) else{return .white}
        func linear(_ v:CGFloat)->CGFloat{v<=0.04045 ? v/12.92:pow((v+0.055)/1.055,2.4)}
        let luminance=linear(rgb.redComponent)*0.2126+linear(rgb.greenComponent)*0.7152+linear(rgb.blueComponent)*0.0722
        return luminance>0.179 ? NSColor(white:0.025,alpha:1):NSColor(white:0.99,alpha:1)
    }
    private func seed(_ value: Int) -> CGFloat {
        var n = UInt64(truncatingIfNeeded: value) &* 6364136223846793005 &+ 1442695040888963407
        n ^= n >> 29; n &*= 0x9e3779b97f4a7c15; n ^= n >> 32; return CGFloat(n & 0xffff) / 65535
    }
    private func unit(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
    func displayIfNeeded() {
        for node in nodes.values { node.text.displayIfNeeded(); node.fill.displayIfNeeded(); node.letters.forEach { $0.text.displayIfNeeded() } }
    }
}


/// Four original, bounded vector motifs per expressive scene. Design stages
/// add real geometry cumulatively; snapshots never substitute timestamps for edits.
@MainActor final class LyricMotifScene {
    let root = CALayer()
    private let legacy=CALayer(),backdrop=LyricBackdropScene()
    private let marks = (0..<6).map { _ in CAShapeLayer() }
    private let doodle=LyricDoodleScene()
    private struct StaticNarutoMark { let name: String; let radius: CGFloat; let path: CGPath }
    private var staticNarutoMarks: [Int: StaticNarutoMark] = [:]
    private var narutoMarkBuilds = 0, narutoMarkHits = 0
    var doodleDiagnostics:[String:Any]{
        var result = doodle.diagnostics
        result["narutoStaticMarkBuilds"] = narutoMarkBuilds; result["narutoStaticMarkHits"] = narutoMarkHits
        return result
    }
    var backdropDiagnostics:[String:Any]{backdrop.diagnostics}
    private var energy = 0.0, lastTime = 0.0
    var visibleCount: Int { (legacy.isHidden ? 0:marks.filter { !$0.isHidden }.count)+backdrop.visibleLayers }
    init() {
        root.addSublayer(legacy);root.addSublayer(backdrop.root)
        legacy.addSublayer(doodle.root)
        for mark in marks {
            mark.fillColor = nil; mark.lineCap = .round; mark.lineJoin = .round
            mark.allowsEdgeAntialiasing = true; legacy.addSublayer(mark)
        }
    }
    func update(_ state: LyricRenderState, bounds: CGRect, time: Double, displayScale: CGFloat, sample: Bool = false, protectedRects: [CGRect] = []) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        root.frame = bounds; root.contentsScale = displayScale
        let available = state.words.indices.contains(state.activeIndex) && state.style != .simple && !state.isUntimed
        root.opacity = available ? Float(max(0, min(1, state.opacity))) : 0
        legacy.frame=CGRect(origin:.zero,size:bounds.size)
        backdrop.update(state,size:bounds.size,time:time,scale:displayScale,protectedRects:protectedRects,sample:sample)
        legacy.opacity=backdrop.legacyOpacity;legacy.isHidden=legacy.opacity<=0.001
        guard !legacy.isHidden else{return}
        doodle.update(state,bounds:bounds,time:time,scale:displayScale)
        let refined = state.style.hasExpressiveRefinement && state.designIteration >= 5
        let pass = state.styleRefinement
        let wordArtOwnsMarks=state.wordArtRefinement>=3 && [.divideInk,.punkRocker,.sunflower].contains(state.style)
        let count = available && !wordArtOwnsMarks ? (refined ? [0,0,0,1,2,3,4,5,5,6][pass - 1] : min(4, max(0, state.designIteration - 1))) : 0
        let motion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : max(0, min(1.6, state.animationIntensity))
        let t = motion > 0 ? time : 0, dt = max(0, min(0.05, time - lastTime))
        if !sample { lastTime = time; energy += (max(0, min(1, state.energy)) - energy) * (1 - exp(-dt * 8)) }
        let shownEnergy = sample ? max(0, min(1, state.energy)) : energy
        let recipes = refined ? refinedRecipe(state.style) : recipe(state.style, version: state.designIteration), u = max(0.1, bounds.width / 1600)
        if state.style != .shinobi { staticNarutoMarks.removeAll(keepingCapacity: true) }
        let centers = [CGPoint(x: bounds.width * 0.20, y: bounds.height * 0.53),
            CGPoint(x: bounds.width * 0.81, y: bounds.height * 0.53),
            CGPoint(x: bounds.width * 0.32, y: bounds.height * 0.27),
            CGPoint(x: bounds.width * 0.72, y: bounds.height * 0.69),
            CGPoint(x: bounds.width * 0.17, y: bounds.height * 0.77),
            CGPoint(x: bounds.width * 0.83, y: bounds.height * 0.26)]
        for (index, layer) in marks.enumerated() {
            layer.isHidden = index >= count
            guard index < count else { continue }
            let theatrical = state.designIteration >= 5 && (state.style.rendererIndex >= 18 || state.style == .spiderVerse)
            var c = centers[index]
            var r = min(bounds.width * (theatrical ? 0.11 : 0.073), bounds.height * (theatrical ? 0.14 : 0.095))
            if state.designIteration >= 5 && state.style == .alchemy && index == 0 {
                c = CGPoint(x: bounds.width * 0.30, y: bounds.height * 0.50); r = min(bounds.width * 0.18, bounds.height * 0.26)
            }
            if state.designIteration >= 5 && state.style == .jjk && index == 0 {
                c = CGPoint(x: bounds.width * 0.76, y: bounds.height * 0.51); r = min(bounds.width * 0.15, bounds.height * 0.23)
            }
            if refined {
                // Strong lettering owns the middle third. Secondary symbols sit
                // at the perimeter, at different scales, rather than four equal badges.
                let factors: [CGFloat] = [1, 0.74, 0.46, 0.62, 0.42, 0.36]
                r *= factors[index]
                if state.style == .alchemy && index == 0 { c.x = bounds.width * 0.23; r *= 0.8 }
                if pass >= 10 {r *= index==0 ? 1.15:0.9}
                if state.style == .alchemy && state.compositionIteration>=2 && index==0 {c=CGPoint(x:bounds.midX,y:bounds.height*0.5);r=min(bounds.width*0.23,bounds.height*0.28)}
            }
            // These Naruto marks never deform with time; keep their exact
            // geometry while transforms continue animating at display rate.
            let staticNaruto = state.style == .shinobi && ["stars", "triangles", "dots", "grid", "kunai", "sealTag", "tag"].contains(recipes[index])
            if staticNaruto, let cached = staticNarutoMarks[index], cached.name == recipes[index], cached.radius == r {
                narutoMarkHits += 1
            } else {
                let geometry = path(recipes[index], radius: r, time: t, motion: motion)
                layer.path = geometry
                if staticNaruto { staticNarutoMarks[index] = .init(name: recipes[index], radius: r, path: geometry); narutoMarkBuilds += 1 }
                else { staticNarutoMarks.removeValue(forKey: index) }
            }
            layer.position = CGPoint(x: c.x + sin(t * 0.43 + Double(index)) * 3 * u * motion,
                y: c.y + cos(t * 0.36 + Double(index)) * 3 * u * motion)
            layer.contentsScale = displayScale * 2; layer.rasterizationScale = displayScale
            var color = (index % 2 == 0 ? state.primary : state.highlight).blended(withFraction: 0.28, of: .white) ?? .white
            if theatrical {
                let theme: NSColor
                switch state.style {
                case .moonwalk: theme = index == 1 ? .white : NSColor(srgbRed: 0.85, green: 0.80, blue: 0.61, alpha: 1)
                case .blueLock: theme = NSColor(srgbRed: 0.16, green: 0.61, blue: 1, alpha: 1)
                case .alchemy: theme = NSColor(srgbRed: 1, green: 0.35, blue: 0.22, alpha: 1)
                case .shinobi, .haikyuu: theme = NSColor(srgbRed: 1, green: 0.58, blue: 0.19, alpha: 1)
                case .jjk: theme = NSColor(srgbRed: 0.68, green: 0.32, blue: 1, alpha: 1)
                case .punkRocker: theme = NSColor(srgbRed: 1, green: 0.78, blue: 0.20, alpha: 1)
                default: theme = NSColor(srgbRed: 0.97, green: 0.30, blue: 0.37, alpha: 1)
                }
                color = color.blended(withFraction: 0.62, of: theme) ?? theme
            }
            if state.lightBackground { color = color.blended(withFraction: 0.44, of: .black) ?? color }
            layer.strokeColor = color.cgColor
            let filled = ["pigment", "dots", "windows", "shards", "feather", "spider", "glove", "heeltoe", "fedora", "cog", "inkBlade", "talismans", "kunai", "volley", "crow", "strike", "aura", "tornStar", "sticker", "city", "puzzle"].contains(recipes[index])
            layer.fillColor = filled ? color.withAlphaComponent(theatrical ? (recipes[index] == "glove" ? 0.54 : 0.20) : 0.12).cgColor : nil
            layer.lineWidth = u * (["slash", "brush", "feather", "inkBlade"].contains(recipes[index]) ? 4.0 : theatrical ? 2.4 : 1.8)
            layer.opacity = Float((refined ? (index == 0 ? (state.style == .alchemy ? (state.compositionIteration>=2 ? 0.22:0.34):0.56) : 0.38) : theatrical ? 0.68 : 0.34) + shownEnergy * 0.10 + (index == 0 ? 0.06 : 0))
            layer.shadowColor = color.cgColor
            layer.shadowOpacity = theatrical && ["curse", "aura", "chakra"].contains(recipes[index]) ? 0.30 : 0
            layer.shadowRadius = 7 * u; layer.shadowOffset = .zero
            if state.style != .shinobi || layer.shadowOpacity > 0 { layer.shadowPath = layer.path }
            else if layer.shadowPath != nil { layer.shadowPath = nil }
            let swing = recipes[index] == "spider" ? sin(t * 0.75) * 0.15 : sin(t * 0.23 + Double(index)) * 0.035
            layer.transform = CATransform3DMakeRotation(swing * motion, 0, 0, 1)
            if recipes[index] == "spider" { layer.position.y += sin(t * 0.75) * 13 * u * motion }
            if refined && pass >= 7 {
                let pulse = sin(min(1, max(0, state.progress) * 2.5) * .pi) * motion
                let size = 1 + pulse * (index == 0 ? 0.08 : 0.025)
                layer.transform = CATransform3DScale(layer.transform, size, size, 1)
                if recipes[index] == "trajectory" { layer.strokeEnd = 0.24 + CGFloat(max(0, min(1, state.progress))) * 0.76 }
            } else { layer.strokeEnd = 1 }
            if recipes[index] == "heeltoe" { layer.position.x += sin(t * 0.48) * 20 * u * motion }
        }
    }
    private func refinedRecipe(_ style: LyricVisualStyle) -> [String] {
        switch style {
        case .spiderVerse: return ["spider", "webZip", "dots", "impact", "city", "portal"]
        case .blueLock: return ["football", "puzzle", "pitch", "aura", "trajectory", "egoEye"]
        case .alchemy: return ["grandSeal", "chain", "cog", "sparks", "runeOrbit", "metal"]
        case .moonwalk: return ["stage", "fedora", "heeltoe", "glove", "stars", "beam"]
        case .punkRocker: return ["lightning", "stitch", "rivet", "sticker", "scribble", "tornStar"]
        default: return ["stars", "trail", "moon", "triangles", "dots", "grid"]
        }
    }
    private func recipe(_ style: LyricVisualStyle, version: Int) -> [String] {
        if version >= 5 {
            switch style {
            case .spiderVerse: return ["spider", "webZip", "dots", "impact"]
            case .moonwalk: return ["fedora", "glove", "heeltoe", "stage"]
            case .blueLock: return ["football", "strike", "pitch", "aura"]
            case .alchemy: return ["grandSeal", "chain", "sparks", "cog"]
            case .shinobi: return ["kunai", "chakra", "sealTag", "wind"]
            case .haikyuu: return ["volley", "courtNet", "ballArc", "crow"]
            case .jjk: return ["curse", "inkBlade", "talismans", "curseRibbons"]
            default: break
            }
        }
        switch style {
        case .ship: return ["sail", "wave", "compass", "wake"]
        case .fisheye, .fisheyeVisual: return ["lens", "sparkle", "iris", "grid"]
        case .visual: return ["petal", "quill", "pigment", "swirl"]
        case .constellation: return ["stars", "trail", "moon", "triangles"]
        case .spotlight: return ["iris", "beam", "brackets", "dots"]
        case .ribbon: return ["ribbon", "beads", "flag", "knot"]
        case .divideInk: return ["brush", "pigment", "drag", "rake"]
        case .sunflower: return ["facade", "dots", "windows", "trail"]
        case .spiderVerse: return ["web", "speed", "impact", "shards"]
        case .sharks: return ["teeth", "tail", "diamonds", "fan"]
        case .punkRocker: return ["lightning", "shield", "stitch", "rivet"]
        case .moonwalk: return ["fedora", "moon", "footsteps", "stars"]
        case .blueLock: return ["football", "puzzle", "pitch", "shards"]
        case .alchemy: return ["seal", "chain", "sparks", "metal"]
        case .shinobi: return ["shuriken", "spiral", "tag", "wind"]
        case .haikyuu: return ["volleyball", "net", "trajectory", "feather"]
        case .jjk: return ["domain", "slash", "tag", "spines"]
        default: return ["wave", "sparkle", "trail", "dots"]
        }
    }
    private func path(_ name: String, radius r: CGFloat, time: Double, motion: Double) -> CGPath {
        let p = CGMutablePath(), phase = time * 0.22 * motion
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * r, y: y * r) }
        func line(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat) { p.move(to: point(x, y)); p.addLine(to: point(a, b)) }
        func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) { p.addEllipse(in: CGRect(x: (x - radius) * r, y: (y - radius) * r, width: radius * r * 2, height: radius * r * 2)) }
        func polygon(_ points: [(CGFloat, CGFloat)]) {
            guard let first = points.first else { return }; p.move(to: point(first.0, first.1))
            points.dropFirst().forEach { p.addLine(to: point($0.0, $0.1)) }; p.closeSubpath()
        }
        func arc(_ radius: CGFloat, _ start: Double, _ end: Double) { p.addArc(center: .zero, radius: radius * r, startAngle: start + phase, endAngle: end + phase, clockwise: false) }
        switch name {
        case "egoEye":
            p.move(to: point(-1,0)); p.addQuadCurve(to: point(1,0), control: point(0,0.85)); p.addQuadCurve(to: point(-1,0), control: point(0,-0.85))
            circle(0,0,0.34); circle(0,0,0.14)
            for i in 0..<8 { let a = Double(i) / 8 * .pi * 2; line(cos(a)*0.46,sin(a)*0.46,cos(a)*0.63,sin(a)*0.63) }
        case "runeOrbit":
            arc(0.9,0.1,5.8)
            for i in 0..<12 {
                let a = Double(i) / 12 * .pi * 2 + phase, x=cos(a), y=sin(a)
                line(x*0.77,y*0.77,x*0.99,y*0.99)
                line(x*0.88-y*0.07,y*0.88+x*0.07,x*0.88+y*0.07,y*0.88-x*0.07)
            }
        case "sticker":
            polygon([(-1,-0.55),(-0.70,0.67),(0.77,0.80),(1,-0.47),(0.56,-0.76)])
            line(-0.60,0.22,0.56,0.33); line(-0.52,-0.12,0.24,-0.05)
            p.move(to:point(0.56,-0.76));p.addLine(to:point(0.56,-0.35));p.addLine(to:point(1,-0.47))
        case "scribble":
            for i in 0..<4 {
                let y = Double(i)*0.24-0.4
                p.move(to:point(-0.95,y));p.addCurve(to:point(0.9,y+0.12),control1:point(-0.4,y+0.3),control2:point(0.2,y-0.15))
            }
        case "tornStar":
            polygon([(0,1),(0.23,0.38),(0.87,0.60),(0.48,0.08),(1,-0.17),(0.36,-0.30),(0.42,-1),(-0.06,-0.46),(-0.65,-0.84),(-0.42,-0.17),(-1,0.16),(-0.32,0.30)])
        case "city":
            for i in 0..<5 {
                let x=Double(i)*0.39-0.95, top=0.3+abs(sin(Double(i)*2.7))*0.7
                p.addRect(CGRect(x:x*r,y:-0.7*r,width:0.32*r,height:(top+0.7)*r))
                for row in 0..<3 { line(x+0.08,Double(row)*0.25-0.4,x+0.23,Double(row)*0.25-0.4) }
            }
        case "portal":
            for i in 0..<9 { let a=Double(i)/9 * .pi*2; p.addArc(center:.zero,radius:r,startAngle:a+0.04,endAngle:a+0.41,clockwise:false) }
            polygon([(0,0.72),(0.62,0.36),(0.62,-0.36),(0,-0.72),(-0.62,-0.36),(-0.62,0.36)])
        case "spider":
            circle(0,-0.22,0.25); circle(0,0.16,0.15)
            for side in [-1.0,1.0] { for i in 0..<4 {
                let y = 0.28 - Double(i) * 0.19, spread = 0.60 + Double(i % 2) * 0.16
                p.move(to: point(side * 0.12,y)); p.addLine(to: point(side * spread,y + (i < 2 ? 0.30 : -0.15)))
                p.addLine(to: point(side * (0.91 + Double(i % 2) * 0.08),y + (i < 2 ? 0.48 : -0.38)))
            } }
            line(0,0.32,0,1.3)
        case "webZip":
            p.move(to: point(0.28,1.0)); p.addQuadCurve(to: point(-0.25,-0.85), control: point(-0.12,0.4))
            circle(-0.25,-0.85,0.10)
            for i in 0..<5 { let x = Double(i)*0.22-0.5; line(x,0.6,x+0.55,0.92) }
        case "glove":
            p.move(to: point(-0.30,-0.75)); p.addLine(to: point(0.37,-0.75)); p.addLine(to: point(0.48,-0.28))
            p.addQuadCurve(to: point(0.53,0.53), control: point(0.82,0.65)); p.addQuadCurve(to: point(0.38,0.48),control:point(0.43,0.72))
            p.addLine(to:point(0.31,0.02));p.addLine(to:point(0.27,0.90));p.addQuadCurve(to:point(0.10,0.90),control:point(0.17,1.06));p.addLine(to:point(0.08,0.16))
            p.addLine(to:point(-0.02,1.0));p.addQuadCurve(to:point(-0.20,0.98),control:point(-0.13,1.12));p.addLine(to:point(-0.18,0.14))
            p.addLine(to:point(-0.32,0.80));p.addQuadCurve(to:point(-0.49,0.74),control:point(-0.46,0.93));p.addLine(to:point(-0.36,-0.07))
            p.addQuadCurve(to:point(-0.74,0.06),control:point(-0.71,0.42));p.addQuadCurve(to:point(-0.76,-0.17),control:point(-0.90,0.0));p.addLine(to:point(-0.30,-0.75));p.closeSubpath()
            for i in 0..<12 { circle(sin(Double(i)*7)*0.26,-0.30+Double(i%4)*0.12,0.018) }
        case "heeltoe":
            for i in 0..<3 {
                let x = Double(i)*0.70-0.85, lift = sin(time*0.7+Double(i))*0.08*motion
                p.move(to:point(x-0.2,lift));p.addLine(to:point(x-0.16,lift+0.2));p.addLine(to:point(x+0.02,lift+0.15))
                p.addQuadCurve(to:point(x+0.50,lift-0.02),control:point(x+0.52,lift+0.18));p.addQuadCurve(to:point(x+0.42,lift-0.14),control:point(x+0.55,lift-0.13))
                p.addLine(to:point(x-0.2,lift-0.14));p.closeSubpath();line(x-0.18,lift-0.18,x-0.05,lift-0.18)
                line(x-0.38,lift-0.24,x+0.35,lift-0.24)
            }
        case "stage":
            polygon([(-0.10,0.85),(0.10,0.85),(0.85,-0.85),(-0.85,-0.85)])
            for i in 0..<9 { let x=sin(Double(i)*8.2)*0.9,y=cos(Double(i)*4.4)*0.8;line(x-0.035,y,x+0.035,y);line(x,y-0.05,x,y+0.05) }
        case "grandSeal":
            for ring in [0.64,0.82,1.0] { arc(ring,0.10,5.9) }
            polygon([(0,0.77),(-0.67,-0.38),(0.67,-0.38)]);polygon([(0,-0.77),(-0.67,0.38),(0.67,0.38)])
            for i in 0..<32 {
                let a = Double(i) / 32 * .pi * 2 + phase
                line(cos(a)*0.86,sin(a)*0.86,cos(a)*0.96,sin(a)*0.96)
                if i%3==0 { let b=a+0.035;line(cos(a)*0.91,sin(a)*0.91,cos(b)*0.91,sin(b)*0.91) }
            }
        case "cog":
            var points:[(CGFloat,CGFloat)]=[]
            for i in 0..<48 { let a=Double(i)/48 * .pi*2+phase, d = i%4<2 ? 0.85 : 1.0;points.append((cos(a)*d,sin(a)*d)) };polygon(points);circle(0,0,0.55)
        case "kunai":
            polygon([(0,1.0),(-0.28,0.20),(0,0.05),(0.28,0.20)]);polygon([(-0.08,0.04),(0.08,0.04),(0.08,-0.65),(-0.08,-0.65)])
            circle(0,-0.82,0.16);for i in 0..<5 {let y=Double(i)*0.11-0.58;line(-0.10,y,0.10,y+0.09)};line(0,0.12,0,0.82)
        case "chakra":
            for i in 0...95 {let a=Double(i)/95 * .pi*5+phase,d=0.08+Double(i)/95*0.8;let q=point(cos(a)*d,sin(a)*d);if i==0 {p.move(to:q)}else{p.addLine(to:q)}}
            arc(1.0,0.3,2.2);arc(1.0,3.1,5.2)
        case "sealTag", "talismans":
            let count = name == "talismans" ? 2 : 1
            for i in 0..<count {
                let x=Double(i)*0.65-Double(count-1)*0.33,y=Double(i)*0.16
                polygon([(x-0.29,y-0.80),(x+0.28,y-0.74),(x+0.32,y+0.72),(x-0.25,y+0.79)])
                for mark in 0..<5 {let v=Double(mark)*0.23-0.45;line(x-0.12,y+v,x+0.12,y+v+0.04);line(x,y+v-0.05,x+0.04,y+v+0.09)}
                circle(x,y+0.55,0.10)
            }
        case "volley":
            circle(0,0,0.94)
            for i in 0..<3 {let a=Double(i)/3 * .pi*2+phase*0.5;p.move(to:.zero);p.addQuadCurve(to:point(cos(a)*0.93,sin(a)*0.93),control:point(cos(a+0.8)*0.7,sin(a+0.8)*0.7));p.move(to:point(cos(a+0.13)*0.28,sin(a+0.13)*0.28));p.addQuadCurve(to:point(cos(a+0.27)*0.93,sin(a+0.27)*0.93),control:point(cos(a+1.0)*0.7,sin(a+1.0)*0.7))}
        case "courtNet":
            line(-1.0,-0.85,-1.0,1.0);line(1.0,-0.85,1.0,1.0)
            for row in 0...4 {let y=Double(row)*0.35-0.65;p.move(to:point(-1,y));p.addQuadCurve(to:point(1,y),control:point(0,y-0.12))}
            for col in -3...3 {let x=Double(col)/4;line(x,-0.66,x,0.74)}
        case "ballArc":
            p.move(to:point(-1,-0.5));p.addQuadCurve(to:point(1,0.25),control:point(-0.15,1.1))
            let travel=(sin(time*0.55*motion)+1)/2, x = -1+travel*2, y = pow(1-travel,2)*(-0.5)+2*(1-travel)*travel*1.1+travel*travel*0.25
            circle(x,y,0.14);line(-0.85,-0.65,0.85,-0.65)
        case "crow":
            for i in 0..<5 {let a=Double(i)*0.16;p.move(to:point(-0.65,-0.55));p.addQuadCurve(to:point(0.80-a,0.85-a*0.4),control:point(-0.75,0.6));p.addQuadCurve(to:point(-0.65,-0.55),control:point(0.15-a,-0.22));p.closeSubpath()}
        case "strike":
            polygon([(-0.22,0.85),(0.15,0.85),(0.12,-0.1),(0.78,-0.45),(0.74,-0.70),(-0.18,-0.60),(-0.35,-0.25)])
            for i in 0..<4 {let y=Double(i)*0.13-0.12;line(-0.18,y,0.1,y+0.05)}
            for i in 0..<3 {let y=Double(i)*0.25-0.25;line(-1.0,y,-0.55,y+0.1)}
            p.move(to:point(0.4,0.45));p.addLine(to:point(0.65,0.45));p.addCurve(to:point(0.85,0.45),control1:point(0.58,0.75),control2:point(0.95,0.75));p.addLine(to:point(1,0.45))
        case "aura":
            for i in 0..<5 {let a=Double(i)*0.34-0.7;p.move(to:point(cos(a)*0.25,sin(a)*0.25));p.addLine(to:point(cos(a)*0.8,sin(a)*0.8));p.addLine(to:point(cos(a+0.12)*0.56,sin(a+0.12)*0.56));p.addLine(to:point(cos(a+0.10)*1.1,sin(a+0.10)*1.1))}
        case "curse":
            for band in 0..<3 {
                for i in 0...90 {let a=Double(i)/90 * .pi*1.75+Double(band)*0.25+phase, d=0.70+Double(band)*0.12+sin(Double(i)*1.7+time*0.5*motion)*0.023;let q=point(cos(a)*d,sin(a)*d);if i==0{p.move(to:q)}else{p.addLine(to:q)}}
            }
        case "inkBlade":
            p.move(to:point(-0.85,-0.9));p.addCurve(to:point(0.85,0.95),control1:point(0.05,-0.20),control2:point(0.20,0.55));p.addCurve(to:point(-0.85,-0.9),control1:point(-0.15,0.15),control2:point(-0.25,-0.45));p.closeSubpath()
            line(-0.7,-0.95,0.85,0.7)
        case "curseRibbons":
            for i in 0..<4 {let y=Double(i)*0.30-0.5;p.move(to:point(-1,y));p.addCurve(to:point(1,y+0.3),control1:point(-0.45,y+0.55),control2:point(0.15,y-0.4));p.addCurve(to:point(-0.9,y-0.02),control1:point(0.2,y-0.22),control2:point(-0.3,y+0.4))}
        case "sail":
            line(0,-0.7,0,0.85); polygon([(0,0.8),(-0.7,-0.25),(0.55,-0.25)]); line(-0.8,-0.45,0.75,-0.45)
        case "wave", "wake", "wind", "drag", "ribbon", "trail", "trajectory":
            let lanes = name == "wake" || name == "wind" ? 3 : 1
            for lane in 0..<lanes {
                for i in 0...45 {
                    let x = Double(i) / 45 * 2 - 1
                    let y = sin(x * (name == "ribbon" ? 5 : 3) + phase * 2 + Double(lane) * 0.4) * 0.30 + Double(lane) * 0.19
                    let q = point(x, y); if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
                }
            }
            if name == "trajectory" { circle(0.86,0.12,0.11) }
            if name == "trail" { polygon([(0.7,0.22),(0.86,0.42),(0.93,0.15),(1.1,0.05),(0.86,-0.03),(0.8,-0.20)]) }
        case "compass", "sparkle", "sparks", "stars":
            let positions: [(CGFloat,CGFloat)] = name == "stars" ? [(-0.6,0.45),(0.5,0.5),(-0.2,-0.5),(0.8,-0.3)] : [(0,0)]
            for (x,y) in positions { line(x-0.13,y,x+0.13,y); line(x,y-0.19,x,y+0.19); if name == "compass" { circle(x,y,0.7) } }
            if name == "sparks" { line(-0.8,-0.3,-0.45,-0.1); line(0.6,-0.2,0.9,-0.4); line(0.5,0.5,0.65,0.85) }
        case "lens", "iris", "moon", "domain":
            let count = name == "domain" ? 3 : 2
            for i in 0..<count { arc(0.64 + Double(i) * 0.13, Double(i) * 0.8, Double(i) * 0.8 + (name == "moon" ? 4.6 : 2.2)) }
            if name == "iris" { for i in 0..<6 { let a = Double(i) * .pi / 3 + phase; line(cos(a)*0.8,sin(a)*0.8,cos(a+0.5)*0.4,sin(a+0.5)*0.4) } }
            if name == "lens" { line(0.4,-0.4,0.95,-0.95) }
        case "grid", "facade", "pitch", "net":
            for i in -3...3 {
                let x = Double(i) / 3
                line(x,-0.75,name == "facade" ? x*0.32 : x,0.75)
                line(-1,x*0.75,1,x*0.75)
            }
            if name == "pitch" { circle(0,0,0.38); polygon([(-1,-0.75),(1,-0.75),(1,0.75),(-1,0.75)]) }
        case "petal", "swirl", "knot", "tail":
            let loops = name == "petal" ? 4 : 2
            for i in 0..<loops {
                let a = Double(i) / Double(loops) * .pi * 2
                p.move(to: .zero); p.addCurve(to: .zero, control1: point(cos(a-0.5)*1.4,sin(a-0.5)*1.4), control2: point(cos(a+0.5)*1.4,sin(a+0.5)*1.4))
            }
        case "quill", "feather":
            p.move(to: point(-0.8,-0.7)); p.addCurve(to: point(0.6,0.8), control1: point(-0.1,0.4), control2: point(0.0,0.9))
            for i in 0..<7 { let y = Double(i)/7; line(-0.45+y*0.85,-0.4+y,0.2+y*0.5,-0.5+y) }
        case "pigment", "dots", "rivet", "beads":
            for i in 0..<15 {
                let x = name == "beads" ? Double(i)/7-1 : sin(Double(i)*12.7)*0.9
                let y = name == "beads" ? sin(x*3+phase)*0.3 : cos(Double(i)*8.3)*0.7
                circle(x,y,name == "pigment" ? 0.025+Double(i%3)*0.013 : 0.025)
            }
        case "triangles", "shards":
            for i in 0..<5 { let x = Double(i)*0.35-0.75, y = sin(Double(i)*3.7)*0.5; polygon([(x,y),(x+0.12,y+0.22),(x+0.25,y-0.1)]) }
        case "beam", "brackets":
            if name == "beam" { polygon([(-0.25,0.8),(0.25,0.8),(0.9,-0.7),(-0.9,-0.7)]) }
            else { p.move(to: point(-0.4,0.8)); p.addLine(to: point(-0.9,0.8)); p.addLine(to: point(-0.9,-0.8)); p.addLine(to: point(-0.4,-0.8)); line(0.4,0.8,0.9,0.8); line(0.9,0.8,0.9,-0.8); line(0.9,-0.8,0.4,-0.8) }
        case "flag", "tag", "metal":
            polygon([(-0.55,-0.75),(0.5,-0.65),(0.6,0.7),(-0.45,0.8)])
            for i in 0..<4 { let y = Double(i)*0.22-0.3; line(-0.25,y,0.3,y+0.02) }
            if name == "metal" { circle(-0.35,0.6,0.04); circle(0.4,-0.5,0.04) }
        case "brush", "rake", "stitch", "speed", "spines":
            for i in 0..<9 {
                let y = Double(i)/9*1.4-0.7, x = sin(Double(i)*8.2)*0.1
                line(-0.85+x,y,0.75-x,y+(name == "speed" ? 0.3 : 0.08))
                if name == "stitch" { line(-0.2,y-0.1,0.1,y+0.15) }
                if name == "spines" { line(0.6,y,0.9,y+0.15) }
            }
        case "windows":
            for i in 0..<12 { let x = Double(i%4)*0.4-0.65,y = Double(i/4)*0.45-0.5; polygon([(x,y),(x+0.16,y),(x+0.16,y+0.24),(x,y+0.24)]) }
        case "web":
            for i in 0...4 { let a=Double(i)/4 * .pi/2; line(-0.9,0.9,-0.9+cos(a)*1.7,0.9-sin(a)*1.7) }
            for i in 1...3 { let v=Double(i)*0.5; p.move(to: point(-0.9+v,0.9)); p.addQuadCurve(to: point(-0.9,0.9-v), control: point(-0.9+v*0.22,0.9-v*0.22)) }
        case "impact", "lightning", "slash":
            if name == "lightning" { polygon([(0.2,0.9),(-0.6,-0.1),(-0.05,-0.05),(-0.4,-0.95),(0.7,0.2),(0.1,0.12)]) }
            else if name == "slash" { p.move(to: point(-0.8,-0.7)); p.addCurve(to: point(0.8,0.9), control1: point(0.6,-0.5), control2: point(-0.1,0.5)); line(-0.6,-0.8,0.8,0.6) }
            else { for i in 0..<8 { let a=Double(i) * Double.pi/4; line(cos(a)*0.4,sin(a)*0.4,cos(a)*0.9,sin(a)*0.9) } }
        case "teeth", "fan", "seal":
            circle(0,0,0.82)
            if name == "seal" { polygon([(0,0.75),(-0.65,-0.38),(0.65,-0.38)]); polygon([(0,-0.7),(-0.62,0.35),(0.62,0.35)]); circle(0,0,0.5) }
            else { for i in 0..<12 { let a=Double(i) * Double.pi/6+phase; if name == "teeth" { polygon([(cos(a-0.05)*0.8,sin(a-0.05)*0.8),(cos(a)*0.5,sin(a)*0.5),(cos(a+0.05)*0.8,sin(a+0.05)*0.8)]) } else { line(0,0,cos(a)*0.8,sin(a)*0.8) } } }
        case "diamonds":
            for i in 0..<4 { let x=Double(i)*0.45-0.7; polygon([(x,0.2),(x+0.12,0),(x,-0.2),(x-0.12,0)]) }
        case "shield":
            p.move(to: point(-0.7,0.75)); p.addLine(to: point(0.65,0.65)); p.addLine(to: point(0.55,-0.25)); p.addQuadCurve(to: point(0,-0.85), control: point(0.3,-0.7)); p.addQuadCurve(to: point(-0.6,-0.15), control: point(-0.4,-0.65)); p.closeSubpath(); line(-0.4,0.3,0.4,0.25)
        case "fedora":
            p.move(to: point(-0.95,-0.2)); p.addQuadCurve(to: point(0.95,-0.3),control: point(0,-0.58)); p.addQuadCurve(to: point(-0.95,-0.2),control: point(0,0.05)); polygon([(-0.55,-0.2),(-0.4,0.55),(0.1,0.4),(0.45,0.5),(0.63,-0.23)]); line(-0.5,0.03,0.57,0.0)
        case "footsteps":
            for i in 0..<3 { let x = Double(i)*0.65-0.7+sin(phase)*0.1; p.addRoundedRect(in:CGRect(x:x*r,y:(i%2==0 ? -0.2:0.2)*r,width:0.45*r,height:0.14*r),cornerWidth:r*0.07,cornerHeight:r*0.07) }
        case "football", "volleyball":
            circle(0,0,0.78)
            if name == "football" {
                var points:[(CGFloat,CGFloat)]=[]; for i in 0..<5 { let a=Double(i)/5 * Double.pi*2; points.append((cos(a)*0.32,sin(a)*0.32)); line(cos(a)*0.32,sin(a)*0.32,cos(a)*0.77,sin(a)*0.77) }; polygon(points)
            } else { for i in 0..<3 { let a=Double(i)/3 * Double.pi*2; p.move(to:.zero); p.addQuadCurve(to:point(cos(a)*0.77,sin(a)*0.77),control:point(cos(a+0.9)*0.65,sin(a+0.9)*0.65)) } }
        case "puzzle":
            p.move(to:point(-0.85,-0.7));p.addLine(to:point(0.8,-0.7));p.addLine(to:point(0.8,-0.1));p.addCurve(to:point(0.8,0.3),control1:point(0.35,-0.3),control2:point(0.35,0.5));p.addLine(to:point(0.8,0.75));p.addLine(to:point(-0.85,0.75));p.closeSubpath();line(-0.1,-0.7,-0.1,0.75)
        case "chain":
            for i in 0..<5 { let x=Double(i)*0.35-0.8; p.addRoundedRect(in:CGRect(x:x*r,y:-0.15*r,width:0.5*r,height:0.3*r),cornerWidth:r*0.15,cornerHeight:r*0.15) }
        case "shuriken":
            var points:[(CGFloat,CGFloat)]=[]; for i in 0..<8 { let a=Double(i) * Double.pi/4+phase, d=i%2==0 ? 0.85 : 0.25;points.append((cos(a)*d,sin(a)*d)) };polygon(points);circle(0,0,0.10)
        case "spiral":
            for i in 0...70 { let a=Double(i)/70 * Double.pi*4, d=0.05+Double(i)/70*0.72;let q=point(cos(a+phase)*d,sin(a+phase)*d);if i==0 {p.move(to:q)}else{p.addLine(to:q)} }
        default: circle(0,0,0.5)
        }
        return p
    }
}


/// Retained, original stage geometry. Nine cumulative additions sit behind
/// source words; actor motion changes transforms/paths without reshaping glyphs.
@MainActor private final class LyricStagecraftScene {
    let root=CALayer()
    private let pieces=(0..<9).map{_ in CAShapeLayer()}
    private var key="",ballPhase=0.0,ballVelocity=0.0
    var visibleCount:Int{pieces.filter{!$0.isHidden}.count}
    var diagnostics:[String:Any]{["phase":ballPhase,"velocity":ballVelocity,"layers":visibleCount,"ballX":pieces[0].position.x,"ballY":pieces[0].position.y,"pathBuilds":pathBuilds]}
    private var pathBuilds=0
    init(){for piece in pieces{piece.fillColor=nil;piece.lineCap = .round;piece.lineJoin = .round;root.addSublayer(piece)}}
    func update(_ state:LyricRenderState,bounds:CGRect,time:Double,delta:Double,settled:Bool,motion:Double,scale:CGFloat){
        let styles:[LyricVisualStyle]=[.spiderVerse,.blueLock,.alchemy,.moonwalk]
        root.frame=bounds;root.opacity=styles.contains(state.style)&&state.words.indices.contains(state.activeIndex) ? 1:0
        guard root.opacity>0 else{return}
        let pass=state.styleRefinement,w=bounds.width,h=bounds.height,u=max(0.1,w/1600)
        let next="\(state.style)|\(pass)|\(bounds.size)"
        if key != next{key=next;build(state,bounds:bounds)}
        let cream=state.primary.blended(withFraction:0.85,of:.white) ?? .white
        let tint=state.highlight.blended(withFraction:state.style == .moonwalk ? 0.55:0.25,of:state.style == .moonwalk ? NSColor(srgbRed:0.95,green:0.76,blue:0.35,alpha:1):.white) ?? .white
        for(i,piece)in pieces.enumerated(){piece.isHidden=i>=pass-1;piece.contentsScale=scale*1.6;piece.strokeColor=(i%2==0 ? tint:cream).cgColor;piece.lineWidth=max(0.7,u*(i==0 ? 2:1.2));piece.opacity=Float(i==0 ? 0.58:0.30);piece.fillColor=nil;piece.transform=CATransform3DIdentity;piece.position = .zero;piece.strokeEnd=1}
        guard pass>=2 else{return}
        if state.style == .blueLock {
            // Continuous spring follows an unwrapped cue phase. Neither a word
            // boundary nor a seek can teleport the football's presentation.
            let target=Double(max(0,state.activeIndex))+(state.isLyricRest ? 1:max(0,min(1,state.progress)))
            if settled||abs(target-ballPhase)>8{ballPhase=target;ballVelocity=0}
            else{let omega=12.0,decay=exp(-omega*delta),difference=ballPhase-target,step=(ballVelocity+omega*difference)*delta;ballPhase=target+(difference+step)*decay;ballVelocity=(ballVelocity-omega*step)*decay}
            let phase=motion>0 ? ballPhase:target
            // Keep the complete kick below the measured footer lane. The
            // football stays visible instead of crossing bright lyric letters.
            let x=w*(0.20+0.60*(0.5+0.5*sin(phase*0.72))),flight=abs(sin(phase * .pi))
            let actorFit=min(1,h*0.035/max(1,20*u))
            let laneFloor=actorFit<1 ? 20*u*actorFit+max(3,h*0.01):20*u
            let y=max(laneFloor,h*(0.035+flight*0.045))
            let breath=1+sin(time * .pi)*0.055*motion
            pieces[0].position=CGPoint(x:x,y:y);pieces[0].transform=CATransform3DScale(CATransform3DMakeRotation(phase*1.4*motion,0,0,1),breath*actorFit,breath*actorFit,1);pieces[0].fillColor=cream.withAlphaComponent(0.12).cgColor;pieces[0].opacity=0.95;pieces[0].strokeColor=cream.cgColor
            if pass>=3{pieces[1].position=CGPoint(x:x-37*u*actorFit,y:max(h*0.025,14*u*actorFit+2));pieces[1].transform=CATransform3DScale(CATransform3DMakeRotation(-0.2+sin(phase * .pi)*0.18*motion,0,0,1),actorFit,actorFit,1);pieces[1].opacity=0.7}
            if pass>=4{pieces[2].strokeEnd=CGFloat(0.15+max(0,min(1,state.progress))*0.85)}
            if pass>=7{pieces[5].opacity=Float(0.14+sin(max(0,min(1,state.progress)) * .pi)*0.22)}
            if pass>=10{pieces[8].position=CGPoint(x:x,y:max(h*0.025,7*u*actorFit+2));let pulse=1+flight*0.35*motion;pieces[8].transform=CATransform3DMakeScale(pulse*actorFit,pulse*actorFit,1);pieces[8].opacity=Float((1-flight)*0.45)}
        } else if state.style == .spiderVerse {
            pieces[0].fillColor=tint.withAlphaComponent(0.045).cgColor
            if pass>=3{pieces[1].fillColor=cream.withAlphaComponent(0.018).cgColor}
            if pass>=4{pieces[2].fillColor=tint.withAlphaComponent(0.24).cgColor;pieces[2].strokeColor=nil}
            if pass>=7{pieces[5].strokeEnd=CGFloat(0.12+max(0,min(1,state.progress))*0.88)}
            if pass>=9{pieces[7].opacity=Float(0.18+sin(max(0,min(1,state.progress)) * .pi)*0.24);pieces[7].fillColor=tint.withAlphaComponent(0.025).cgColor}
            if pass>=10{pieces[8].position=CGPoint(x:sin(time*0.45)*2*u*motion,y:0)}
        } else if state.style == .alchemy {
            if pass>=3{pieces[1].fillColor=tint.withAlphaComponent(0.08).cgColor;pieces[1].opacity=0.65}
            if pass>=5{pieces[3].strokeEnd=CGFloat(0.18+max(0,min(1,state.progress))*0.82)}
            if pass>=7{rotate(pieces[5],angle:time*0.055*motion,center:CGPoint(x:w*0.5,y:h*0.5))}
            if pass>=8{rotate(pieces[6],angle:-time*0.075*motion,center:CGPoint(x:w*0.5,y:h*0.5))}
            if pass>=9{pieces[7].opacity=Float(0.16+sin(max(0,min(1,state.progress)) * .pi)*0.35)}
            if pass>=10{pieces[8].fillColor=cream.withAlphaComponent(0.55).cgColor;pieces[8].opacity=0.55}
        } else {
            pieces[0].strokeColor=tint.cgColor;pieces[0].opacity=0.70
            if pass>=3{pieces[1].fillColor=tint.withAlphaComponent(0.55).cgColor;pieces[1].strokeColor=nil}
            if pass>=4{pieces[2].fillColor=tint.withAlphaComponent(0.035).cgColor}
            if pass>=5{pieces[3].fillColor=cream.withAlphaComponent(0.025).cgColor;pieces[3].transform=CATransform3DMakeRotation(sin(time*0.18)*0.015*motion,0,0,1)}
            if pass>=6{pieces[4].fillColor=tint.withAlphaComponent(0.035).cgColor}
            if pass>=8{pieces[6].fillColor=tint.withAlphaComponent(0.20).cgColor}
            if pass>=9{pieces[7].strokeEnd=CGFloat(0.20+max(0,min(1,state.progress))*0.80);pieces[7].opacity=0.75}
            if pass>=10{pieces[8].opacity=0.48}
        }
    }
    private func rotate(_ layer:CALayer,angle:Double,center:CGPoint){var t=CATransform3DMakeTranslation(center.x,center.y,0);t=CATransform3DRotate(t,angle,0,0,1);layer.transform=CATransform3DTranslate(t,-center.x,-center.y,0)}
    private func build(_ state:LyricRenderState,bounds:CGRect){
        pathBuilds+=1
        let w=bounds.width,h=bounds.height,u=max(0.1,w/1600),paths=(0..<9).map{_ in CGMutablePath()}
        func line(_ p:Int,_ x:CGFloat,_ y:CGFloat,_ a:CGFloat,_ b:CGFloat){paths[p].move(to:CGPoint(x:x*w,y:y*h));paths[p].addLine(to:CGPoint(x:a*w,y:b*h))}
        func rect(_ p:Int,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ height:CGFloat){paths[p].addRect(CGRect(x:x*w,y:y*h,width:width*w,height:height*h))}
        func circle(_ p:Int,_ x:CGFloat,_ y:CGFloat,_ radius:CGFloat){paths[p].addEllipse(in:CGRect(x:x*w-radius*u,y:y*h-radius*u,width:radius*u*2,height:radius*u*2))}
        func polygon(_ p:Int,_ values:[CGPoint]){guard let first=values.first else{return};paths[p].move(to:CGPoint(x:first.x*w,y:first.y*h));for point in values.dropFirst(){paths[p].addLine(to:CGPoint(x:point.x*w,y:point.y*h))};paths[p].closeSubpath()}
        if state.style == .spiderVerse {
            polygon(0,[.init(x:0.10,y:0.34),.init(x:0.88,y:0.32),.init(x:0.91,y:0.65),.init(x:0.12,y:0.68)])
            rect(1,0.13,0.74,0.74,0.14);rect(1,0.13,0.12,0.74,0.14)
            for row in 0..<5{for col in 0..<8{circle(2,0.13+CGFloat(col)*0.011,0.36+CGFloat(row)*0.026,1.1+CGFloat(col%3))}}
            line(3,0.08,0.29,0.92,0.29);line(3,0.08,0.71,0.92,0.71)
            for i in 0..<5{line(4,0.15+CGFloat(i)*0.016,0.91,0.16+CGFloat(i)*0.016,0.94)}
            paths[5].move(to:CGPoint(x:w*0.88,y:h*0.82));paths[5].addQuadCurve(to:CGPoint(x:w*0.68,y:h*0.50),control:CGPoint(x:w*1.02,y:h*0.48))
            polygon(6,[.init(x:0.88,y:0.32),.init(x:0.85,y:0.36),.init(x:0.90,y:0.37)])
            for i in 0..<12{let a=Double(i)/12 * .pi*2;line(7,0.50+cos(a)*0.37,0.50+sin(a)*0.18,0.50+cos(a)*0.40,0.50+sin(a)*0.22)}
            line(8,0.12,0.315,0.89,0.295);line(8,0.10,0.685,0.87,0.705)
        } else if state.style == .blueLock {
            let r=17*u;paths[0].addEllipse(in:CGRect(x:-r,y:-r,width:r*2,height:r*2));for i in 0..<5{let a=Double(i)/5 * .pi*2;paths[0].move(to:CGPoint(x:cos(a)*r*0.45,y:sin(a)*r*0.45));paths[0].addLine(to:CGPoint(x:cos(a)*r,y:sin(a)*r))};paths[0].addEllipse(in:CGRect(x:-r*0.35,y:-r*0.35,width:r*0.7,height:r*0.7))
            paths[1].move(to:CGPoint(x:-16*u,y:2*u));paths[1].addLine(to:CGPoint(x:-12*u,y:21*u));paths[1].addLine(to:CGPoint(x:0,y:18*u));paths[1].addQuadCurve(to:CGPoint(x:34*u,y:0),control:CGPoint(x:37*u,y:17*u));paths[1].addLine(to:CGPoint(x:-16*u,y:-3*u));paths[1].closeSubpath()
            paths[2].move(to:CGPoint(x:w*0.18,y:h*0.035));paths[2].addQuadCurve(to:CGPoint(x:w*0.82,y:h*0.035),control:CGPoint(x:w*0.50,y:h*0.125))
            // The Editorial slot owns the single perspective pitch. The old
            // second rectangular field is retired; keep this cached slot empty.
            for i in 0..<6{rect(4,0.17+CGFloat(i)*0.13,0.73,0.06,0.035)}
            for i in 0..<8{line(5,0.15+CGFloat(i)*0.10,0.40,0.17+CGFloat(i)*0.10,0.44)}
            for i in 0..<8{circle(6,0.20+CGFloat(i)*0.085,0.36,2.3)}
            line(7,0.17,0.69,0.42,0.71);line(7,0.58,0.71,0.83,0.69)
            paths[8].addEllipse(in:CGRect(x:-27*u,y:-5*u,width:54*u,height:10*u))
        } else if state.style == .alchemy {
            circle(0,0.50,0.50,min(w,h)*0.24/u)
            for x in [0.19,0.76]{for y in [0.37,0.57]{rect(1,x,y,0.045,0.07);for i in 0..<4{line(1,x+0.005+Double(i)*0.009,y+0.005,x+0.010+Double(i)*0.009,y+0.065)}}}
            line(2,0.25,0.43,0.75,0.43);line(2,0.25,0.57,0.75,0.57)
            for i in 0..<16{let a=Double(i)/16 * .pi*2,c=CGPoint(x:0.50+cos(a)*0.27,y:0.50+sin(a)*0.28);line(3,c.x-0.006,c.y-0.009,c.x+0.006,c.y+0.009);line(3,c.x-0.006,c.y+0.004,c.x+0.007,c.y+0.004)}
            line(4,0.24,0.39,0.76,0.39);for i in 0..<9{circle(4,0.25+CGFloat(i)*0.062,0.39,1.1)}
            for i in 0..<6{let a=Double(i)/6 * .pi*2;line(5,0.5+cos(a)*0.19,0.5+sin(a)*0.22,0.5+cos(a+0.4)*0.19,0.5+sin(a+0.4)*0.22)}
            for i in 0..<24{let a=Double(i)/24 * .pi*2;line(6,0.5+cos(a)*0.31,0.5+sin(a)*0.33,0.5+cos(a)*0.32,0.5+sin(a)*0.34)}
            for i in 0..<12{let a=Double(i)/12 * .pi*2;line(7,0.5+cos(a)*0.31,0.5+sin(a)*0.30,0.5+cos(a)*0.34,0.5+sin(a)*0.34)}
            for i in 0..<18{circle(8,0.20+CGFloat(i)*0.036,0.35+sin(Double(i)*3.4)*0.015,0.8+CGFloat(i%3)*0.3)}
        } else {
            rect(0,0.10,0.22,0.80,0.56);rect(0,0.115,0.235,0.77,0.53)
            for i in 0..<26{circle(1,0.12+CGFloat(i)*0.0304,0.80,2.4);circle(1,0.12+CGFloat(i)*0.0304,0.20,2.4)}
            for side in [0.08,0.86]{polygon(2,[.init(x:side,y:0.84),.init(x:side+0.06,y:0.84),.init(x:side+0.04,y:0.18),.init(x:side,y:0.12)]);for i in 0..<4{line(2,side+0.01+Double(i)*0.011,0.18,side+0.01+Double(i)*0.011,0.82)}}
            polygon(3,[.init(x:0.08,y:0.15),.init(x:0.37,y:0.78),.init(x:0.65,y:0.78)]);polygon(3,[.init(x:0.92,y:0.15),.init(x:0.35,y:0.78),.init(x:0.63,y:0.78)])
            paths[4].addEllipse(in:CGRect(x:w*0.20,y:h*0.16,width:w*0.60,height:h*0.10))
            for side in [0.06,0.93]{for i in 0..<12{rect(5,side,0.17+Double(i)*0.055,0.012,0.022)}}
            let center=CGPoint(x:w*0.5,y:h*0.88);for i in 0..<10{let a=Double(i)/10 * .pi*2,r=CGFloat(i%2==0 ? 22:10)*u,p=CGPoint(x:center.x+cos(a)*r,y:center.y+sin(a)*r);if i==0{paths[6].move(to:p)}else{paths[6].addLine(to:p)}};paths[6].closeSubpath()
            line(7,0.23,0.30,0.77,0.30)
            paths[8].move(to:CGPoint(x:w*0.10,y:h*0.82));paths[8].addQuadCurve(to:CGPoint(x:w*0.90,y:h*0.82),control:CGPoint(x:w*0.50,y:h*0.97));line(8,0.16,0.10,0.84,0.10)
        }
        for(i,path)in paths.enumerated(){pieces[i].path=path}
    }
}

/// One retained peripheral actor per scene. The owning visible/playing clock is
/// shared with lyrics; transforms move cached original vector paths only.
@MainActor private final class LyricDoodleScene {
    let root=CALayer()
    private let actor=CAShapeLayer(),detail=CAShapeLayer(),thread=CAShapeLayer(),trail=CAShapeLayer()
    private var key="",builds=0,sampledTime=0.0
    var diagnostics:[String:Any]{["visible":!root.isHidden,"pathBuilds":builds,"time":sampledTime,"x":actor.position.x,"y":actor.position.y,"layers":4,"rotationX":actor.transform.m11,"rotationY":actor.transform.m12]}
    init(){for item in [thread,trail,actor,detail]{item.fillColor=nil;item.lineCap = .round;item.lineJoin = .round;root.addSublayer(item)}}
    func update(_ state:LyricRenderState,bounds:CGRect,time:Double,scale:CGFloat){
        let visible=state.sceneRefinement>=2 && state.style != .simple && state.style != .blueLock && !state.isUntimed && state.words.indices.contains(state.activeIndex) && !(state.wordArtRefinement>=3 && [.divideInk,.punkRocker,.sunflower].contains(state.style))
        root.isHidden = !visible;root.frame=CGRect(origin:.zero,size:bounds.size)
        guard visible else{return}
        let next="\(state.style)|\(bounds.size)";if next != key{key=next;build(state.style,size:bounds.size);builds+=1}
        let motion=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0:max(0,min(1,state.animationIntensity)),t=motion>0 ? time:0,w=bounds.width,h=bounds.height,u=max(0.1,w/1600)
        sampledTime=t
        let tint=state.primary.blended(withFraction:0.40,of:state.highlight) ?? state.primary
        for item in [actor,detail,thread,trail]{item.contentsScale=scale*1.6;item.strokeColor=tint.withAlphaComponent(state.lightBackground ? 0.65:0.75).cgColor;item.lineWidth=max(0.7,1.4*u);item.fillColor=nil;item.transform=CATransform3DIdentity;item.opacity=0.76;item.isHidden=false}
        var x=w*0.84,y=h*0.80,angle=sin(t*0.7)*0.10*motion
        switch state.style{
        case .spiderVerse:
            let swing=sin(t*0.8)*0.22*motion,length=h*(0.18+sin(t*0.65)*0.014*motion)
            x=w*0.84+sin(swing)*length;y=h*0.98-cos(swing)*length
            thread.position=CGPoint(x:w*0.84,y:h*0.98);thread.transform=CATransform3DMakeRotation(swing,0,0,1);thread.transform=CATransform3DScale(thread.transform,1,length/max(1,h*0.18),1)
            angle=swing;detail.transform=CATransform3DMakeRotation(sin(t*1.9)*0.09*motion,0,0,1);actor.fillColor=tint.withAlphaComponent(0.08).cgColor
        case .divideInk:x=w*0.83+sin(t*0.6)*w*0.016*motion;y=h*0.14;angle = -0.6+sin(t*0.8)*0.08*motion;thread.isHidden=true
        case .sharks:x=w*(0.80+sin(t*0.35)*0.08*motion);y=h*(0.81+sin(t*0.8)*0.025*motion);angle=sin(t*0.7)*0.05*motion;thread.isHidden=true;actor.fillColor=tint.withAlphaComponent(0.08).cgColor
        case .shinobi:x=w*0.15;y=h*0.82;angle=t*0.7*motion;thread.isHidden=true
        case .alchemy:x=w*0.84;y=h*0.83;angle = -t*0.25*motion;thread.isHidden=true
        case .moonwalk:x=w*0.15;y=h*0.81;angle=t*0.42*motion;thread.isHidden=true
        case .haikyuu:x=w*(0.80+sin(t*0.75)*0.055*motion);y=h*(0.78+abs(sin(t*0.75))*0.10*motion);angle=t*0.6*motion;thread.isHidden=true
        case .constellation:x=w*(0.81+sin(t*0.25)*0.055*motion);y=h*(0.82+cos(t*0.25)*0.055*motion);angle=t*0.25*motion;thread.isHidden=true
        default:x+=sin(t*0.6)*w*0.013*motion;y+=cos(t*0.75)*h*0.014*motion;thread.isHidden=true
        }
        actor.position=CGPoint(x:x,y:y);actor.transform=CATransform3DMakeRotation(angle,0,0,1)
        detail.position=actor.position;detail.transform=CATransform3DConcat(actor.transform,detail.transform)
        trail.position=CGPoint(x:x,y:y);trail.opacity=0.25;trail.strokeEnd=CGFloat(0.35+(sin(t*0.8)+1)*0.30)
    }
    private func build(_ style:LyricVisualStyle,size:CGSize){
        let u=max(0.1,size.width/1600),p=CGMutablePath(),d=CGMutablePath(),tail=CGMutablePath(),string=CGMutablePath()
        func line(_ a:CGMutablePath,_ x:Double,_ y:Double,_ xx:Double,_ yy:Double){a.move(to:CGPoint(x:x*u,y:y*u));a.addLine(to:CGPoint(x:xx*u,y:yy*u))}
        func circle(_ a:CGMutablePath,_ x:Double,_ y:Double,_ r:Double){a.addEllipse(in:CGRect(x:(x-r)*u,y:(y-r)*u,width:r*2*u,height:r*2*u))}
        switch style{
        case .spiderVerse:
            circle(p,0,0,9);p.addEllipse(in:CGRect(x:-13*u,y:-30*u,width:26*u,height:36*u))
            for side in [-1.0,1.0]{for i in 0..<4{let yy=Double(i)*7-4;line(d,side*10,yy,side*(28+Double(i)*3),yy+Double(i-2)*9);line(d,side*(28+Double(i)*3),yy+Double(i-2)*9,side*(42+Double(i)*2),yy+Double(i-2)*16)}}
            string.move(to:.zero);string.addLine(to:CGPoint(x:0,y:-size.height*0.18));circle(tail,0,0,46)
        case .shinobi:
            for i in 0..<8{let a=Double(i)/8 * .pi*2,r=Double(i%2==0 ? 43:11);let v=CGPoint(x:cos(a)*r*u,y:sin(a)*r*u);if i==0{p.move(to:v)}else{p.addLine(to:v)}};p.closeSubpath();circle(d,0,0,7);circle(tail,0,0,58)
        case .alchemy:
            for i in 0..<24{let a=Double(i)/24 * .pi*2,r=Double(i%2==0 ? 38:32);let v=CGPoint(x:cos(a)*r*u,y:sin(a)*r*u);if i==0{p.move(to:v)}else{p.addLine(to:v)}};p.closeSubpath();circle(d,0,0,19);circle(tail,0,0,50)
        case .moonwalk:
            circle(p,0,0,40);circle(p,0,0,30);circle(d,0,0,8);line(d,5,12,21,28);line(tail,-45,-45,45,-45)
        case .divideInk:
            line(p,-38,-25,22,25);line(p,-32,-32,28,18);line(p,22,25,42,29);line(p,28,18,42,29);line(d,-38,-25,-48,-39);line(d,-32,-32,-48,-39)
            for i in 0..<5{line(tail,-54+Double(i)*7,-48,-18+Double(i)*7,-40)}
        case .sharks:
            p.move(to:CGPoint(x:-45*u,y:-10*u));p.addQuadCurve(to:CGPoint(x:12*u,y:35*u),control:CGPoint(x:5*u,y:4*u));p.addQuadCurve(to:CGPoint(x:35*u,y:-10*u),control:CGPoint(x:8*u,y:8*u));p.closeSubpath();for i in 0..<3{line(d,-56,Double(-16-i*7),50,Double(-12-i*7))};circle(tail,-50,0,3)
        case .haikyuu:
            circle(p,0,0,32);for i in 0..<3{let a=Double(i) * .pi*2/3;line(d,cos(a)*32,sin(a)*32,cos(a+1.3)*32,sin(a+1.3)*32)};line(tail,-60,-40,12,-45)
        case .ship:
            line(p,0,-25,0,40);line(p,0,40,36,-10);line(p,36,-10,0,-10);line(p,-4,23,-28,-10);line(p,-28,-10,-4,-10);line(d,-40,-20,36,-20);line(d,36,-20,20,-34);line(d,20,-34,-26,-34);line(d,-26,-34,-40,-20);line(tail,-50,-42,50,-42)
        case .fisheye,.fisheyeVisual,.spotlight:
            circle(p,0,0,33);circle(d,0,0,17);for i in 0..<4{let a=Double(i) * .pi/2;line(d,cos(a)*42,sin(a)*42,cos(a)*50,sin(a)*50)};circle(tail,0,0,50)
        case .ribbon:
            p.move(to:CGPoint(x:-45*u,y:-18*u));p.addCurve(to:CGPoint(x:45*u,y:18*u),control1:CGPoint(x:-10*u,y:55*u),control2:CGPoint(x:10*u,y:-55*u));line(d,-35,-13,-45,-30);line(d,35,13,45,30);circle(tail,0,0,42)
        case .sunflower:
            for i in 0..<12{let a=Double(i)/12 * .pi*2;circle(p,cos(a)*28,sin(a)*28,8)};circle(d,0,0,17);circle(tail,0,0,48)
        case .punkRocker:
            p.move(to:CGPoint(x:8*u,y:40*u));for v in [CGPoint(x:-22,y:-3),CGPoint(x:0,y:0),CGPoint(x:-10,y:-40),CGPoint(x:28,y:12),CGPoint(x:5,y:8)]{p.addLine(to:CGPoint(x:v.x*u,y:v.y*u))};p.closeSubpath();circle(d,0,0,50)
        default:
            for i in 0..<8{let a=Double(i)/8 * .pi*2,r=Double(i%2==0 ? 34:10);let v=CGPoint(x:cos(a)*r*u,y:sin(a)*r*u);if i==0{p.move(to:v)}else{p.addLine(to:v)}};p.closeSubpath();circle(d,0,0,46);line(tail,-55,-30,-20,-45)
        }
        actor.path=p;detail.path=d;trail.path=tail;thread.path=string
    }
}

/// Nine independently reviewable additions retain the1.11 baseline art. Paths
/// rebuild on geometry/stage changes, while visible clocks only move/reveal them.
@MainActor private final class LyricEncoreScene {
    let root=CALayer()
    private let pieces=(0..<9).map{_ in CAShapeLayer()},numeral=CATextLayer()
    private var key="",builds=0,numeralKey=""
    var diagnostics:[String:Any]{["pathBuilds":builds,"layers":pieces.filter{!$0.isHidden}.count,"visible":!root.isHidden]}
    init(){for p in pieces{p.fillColor=nil;p.lineCap = .round;p.lineJoin = .round;root.addSublayer(p)};root.addSublayer(numeral);numeral.alignmentMode = .center;numeral.isHidden=true}
    func update(_ state:LyricRenderState,bounds:CGRect,time:Double,motion:Double,scale:CGFloat){
        let styles:[LyricVisualStyle]=[.shinobi,.alchemy,.divideInk,.moonwalk,.sharks],stage=state.sceneRefinement
        root.isHidden = !styles.contains(state.style)||state.isUntimed || !state.words.indices.contains(state.activeIndex)||stage<2
        root.frame=bounds;guard !root.isHidden else{return}
        let next="\(state.style)|\(stage)|\(bounds.size)";if next != key{key=next;build(state.style,bounds:bounds);builds+=1}
        let w=bounds.width,h=bounds.height,u=max(0.1,w/1600),ink=state.highlight.blended(withFraction:0.50,of:state.style == .moonwalk ? NSColor(srgbRed:1,green:0.75,blue:0.35,alpha:1):.white) ?? .white
        for(i,p)in pieces.enumerated(){p.isHidden=i>=stage-1;p.contentsScale=scale*1.8;p.strokeColor=ink.cgColor;p.lineWidth=max(0.8,u*(i%3==0 ? 1.7:1.1));p.opacity=Float(i==0 ? 0.32:0.24);p.fillColor=nil;p.transform=CATransform3DIdentity;p.position = .zero;p.strokeEnd=1}
        if state.style == .alchemy{
            for i in [0,1,2,3,5]{let speed=Double(i%2==0 ? 1:-1)*(0.018+Double(i)*0.005)*motion;rotate(pieces[i],angle:time*speed,center:CGPoint(x:w*0.50,y:h*0.50))}
            if stage>=8{pieces[6].strokeEnd=CGFloat(0.15+max(0,min(1,state.progress))*0.85);pieces[6].opacity=0.50}
        }else if state.style == .shinobi{
            if stage>=4{rotate(pieces[2],angle:sin(time*0.55)*0.04*motion,center:CGPoint(x:w*0.86,y:h*0.19))}
            if stage>=6{pieces[4].strokeEnd=CGFloat(0.45+(sin(time*0.45)+1)*0.25)}
            if stage>=9{pieces[7].opacity=Float(0.16+sin(max(0,min(1,state.progress)) * .pi)*0.22)}
        }else if state.style == .divideInk{
            for i in [1,2,3,6]{pieces[i].strokeColor=state.primary.blended(withFraction:0.70,of:.white)?.cgColor;pieces[i].lineWidth=max(0.6,u);pieces[i].strokeEnd=CGFloat(0.25+(sin(time*0.4+Double(i))+1)*0.375)}
            numeral.isHidden=stage<9;let number=String(1+(state.words.indices.contains(state.activeIndex) ? state.words[state.activeIndex].lineID%9:0)),textKey="\(number)|\(bounds.size)|\(scale)";if numeralKey != textKey{numeralKey=textKey;numeral.string=number;numeral.font=NSFont(name:"MarkerFelt-Thin",size:h*0.64);numeral.fontSize=h*0.64;numeral.frame=CGRect(x:w*0.20,y:h*0.10,width:w*0.60,height:h*0.80);numeral.contentsScale=scale*1.4};numeral.foregroundColor=state.primary.blended(withFraction:0.80,of:.white)?.withAlphaComponent(0.035).cgColor
        }else if state.style == .moonwalk{
            if stage>=5{pieces[3].position=CGPoint(x:sin(time*0.3)*w*0.012*motion,y:0)}
            if stage>=7{rotate(pieces[5],angle:sin(time*0.35)*0.025*motion,center:CGPoint(x:w*0.50,y:h*0.90))}
            if stage>=10{pieces[8].opacity=Float(0.15+sin(max(0,min(1,state.progress)) * .pi)*0.28)}
        }else{
            if stage>=4{pieces[2].position=CGPoint(x:sin(time*0.3)*w*0.04*motion,y:sin(time*0.6)*h*0.015*motion)}
            if stage>=6{pieces[4].position=CGPoint(x:0,y:sin(time*0.6)*h*0.015*motion)}
            if stage>=7{pieces[5].strokeEnd=CGFloat(0.2+max(0,min(1,state.progress))*0.8)}
        }
        if state.style == .shinobi {
            // Each piece is a single stroke-only shape. Bake its own alpha into
            // that stroke instead of opening a large transparency group per
            // piece; the complete Naruto illustration stays present.
            for piece in pieces where !piece.isHidden {
                if let stroke=piece.strokeColor {
                    piece.strokeColor=stroke.copy(alpha:stroke.alpha*CGFloat(piece.opacity))
                }
                piece.opacity=1
            }
        }
        if state.style != .divideInk{numeral.isHidden=true}
    }
    private func rotate(_ p:CALayer,angle:Double,center:CGPoint){var t=CATransform3DMakeTranslation(center.x,center.y,0);t=CATransform3DRotate(t,angle,0,0,1);p.transform=CATransform3DTranslate(t,-center.x,-center.y,0)}
    private func build(_ style:LyricVisualStyle,bounds:CGRect){
        let w=bounds.width,h=bounds.height,u=max(0.1,w/1600),ps=(0..<9).map{_ in CGMutablePath()}
        func line(_ i:Int,_ x:Double,_ y:Double,_ xx:Double,_ yy:Double){ps[i].move(to:CGPoint(x:x*w,y:y*h));ps[i].addLine(to:CGPoint(x:xx*w,y:yy*h))}
        func ring(_ i:Int,_ x:Double,_ y:Double,_ r:Double){ps[i].addEllipse(in:CGRect(x:x*w-r*u,y:y*h-r*u,width:r*2*u,height:r*2*u))}
        func polygon(_ i:Int,_ points:[CGPoint]){for(n,p)in points.enumerated(){let point=CGPoint(x:p.x*w,y:p.y*h);if n==0{ps[i].move(to:point)}else{ps[i].addLine(to:point)}};ps[i].closeSubpath()}
        func rect(_ i:Int,_ x:Double,_ y:Double,_ width:Double,_ height:Double){ps[i].addRect(CGRect(x:x*w,y:y*h,width:width*w,height:height*h))}
        if style == .alchemy{
            ring(0,0.5,0.5,270);ring(1,0.5,0.5,295);ring(1,0.5,0.5,305)
            for sign in [-1.0,1.0]{var points:[CGPoint]=[];for j in 0..<3{let a=Double(j)/3 * .pi*2+sign * .pi/2;points.append(CGPoint(x:0.5+cos(a)*0.18,y:0.5+sin(a)*0.29))};polygon(2,points)}
            for j in 0..<32{let a=Double(j)/32 * .pi*2,x=0.5+cos(a)*0.205,y=0.5+sin(a)*0.33;line(3,x-0.004,y-0.008,x+0.004,y+0.008);line(3,x-0.006,y+0.002,x+0.006,y+0.002)}
            for x in [0.13,0.82]{rect(4,x,0.45,0.05,0.10);for j in 0..<4{line(4,x+0.008+Double(j)*0.01,0.46,x+0.015+Double(j)*0.01,0.54)}}
            for j in 0..<24{let a=Double(j)/24 * .pi*2;line(5,0.5+cos(a)*0.23,0.5+sin(a)*0.37,0.5+cos(a)*0.24,0.5+sin(a)*0.39)}
            for j in 0..<10{line(6,0.22+Double(j)*0.06,0.18,0.235+Double(j)*0.06,0.20)}
            for j in 0..<5{ps[7].addEllipse(in:CGRect(x:w*0.84+Double(j)*6*u,y:h*0.60-Double(j)*15*u,width:14*u,height:23*u))}
            for j in 0..<28{let a=Double(j)/28 * .pi*2;line(8,0.5+cos(a)*0.25,0.5+sin(a)*0.40,0.5+cos(a)*0.26,0.5+sin(a)*0.415)}
        }else if style == .shinobi{
            line(0,0.13,0.13,0.39,0.10);line(0,0.61,0.90,0.87,0.87)
            ring(1,0.15,0.82,61);line(1,0.08,0.86,0.22,0.78)
            ps[2].move(to:CGPoint(x:w*0.82,y:h*0.14));ps[2].addCurve(to:CGPoint(x:w*0.87,y:h*0.24),control1:CGPoint(x:w*0.92,y:h*0.08),control2:CGPoint(x:w*0.94,y:h*0.27));line(2,0.82,0.14,0.90,0.22)
            for x in [0.12,0.83]{rect(3,x,0.25,0.05,0.23);ring(3,x+0.025,0.25,8);ring(3,x+0.025,0.48,8)}
            for j in 0..<3{ring(4,0.50,0.20,80+Double(j)*17)}
            for j in 0..<7{line(5,0.17+Double(j)*0.10,0.81,0.20+Double(j)*0.10,0.84)}
            for j in 0..<22{line(6,0.13+Double(j)*0.032,0.11,0.14+Double(j)*0.032,0.115)}
            for j in 0..<10{line(7,0.36+Double(j)*0.03,0.18,0.37+Double(j)*0.03,0.21)}
            for j in 0..<14{ring(8,0.23+Double(j)*0.04,0.88+sin(Double(j)*2)*0.01,1.1)}
        }else if style == .divideInk{
            for j in 0..<24{line(0,0.10+Double(j)*0.034,0.80+sin(Double(j)*2.4)*0.005,0.125+Double(j)*0.034,0.802+sin(Double(j)*2.4)*0.005)}
            for j in 0..<36{line(1,0.14+Double(j)*0.02,0.18,0.15+Double(j)*0.02,0.18+sin(Double(j)*4.3)*0.008)}
            for j in 0..<14{ring(2,0.12+Double(j)*0.053,0.83+sin(Double(j)*3.2)*0.02,Double(1+j%3))}
            for j in 0..<4{line(3,0.10,0.20+Double(j)*0.02,0.14,0.21+Double(j)*0.02)}
            line(4,0.78,0.11,0.85,0.18);line(4,0.79,0.10,0.86,0.17)
            rect(5,0.12,0.11,0.04,0.05);line(5,0.14,0.16,0.17,0.22)
            ring(6,0.84,0.81,49);line(6,0.81,0.79,0.87,0.83);line(6,0.87,0.83,0.85,0.81)
            for j in 0..<17{line(7,0.20+Double(j)*0.036,0.16,0.22+Double(j)*0.036,0.162)}
            for j in 0..<19{line(8,0.15+Double(j)*0.038,0.85,0.165+Double(j)*0.038,0.85+sin(Double(j)*3.7)*0.007)}
        }else if style == .moonwalk{
            rect(0,0.08,0.14,0.84,0.72)
            for j in 0..<31{ring(1,0.10+Double(j)*0.027,0.13,2.3);ring(1,0.10+Double(j)*0.027,0.87,2.3)}
            ring(2,0.15,0.81,51);ring(2,0.15,0.81,10)
            for side in [0.07,0.89]{for j in 0..<4{line(3,side+Double(j)*0.01,0.19,side+Double(j)*0.01,0.82)}}
            for j in 0..<10{let a=Double(j)/10 * .pi*2,r=Double(j%2==0 ? 0.025:0.010);let p=CGPoint(x:0.5+cos(a)*r,y:0.89+sin(a)*r*1.6);if j==0{ps[4].move(to:CGPoint(x:p.x*w,y:p.y*h))}else{ps[4].addLine(to:CGPoint(x:p.x*w,y:p.y*h))}};ps[4].closeSubpath()
            line(5,0.50,0.88,0.20,0.17);line(5,0.50,0.88,0.80,0.17)
            for j in 0..<7{line(6,0.28+Double(j)*0.07,0.12,0.30+Double(j)*0.07,0.13)}
            for side in [0.05,0.94]{for j in 0..<10{rect(7,side,0.22+Double(j)*0.058,0.011,0.021)}}
            for j in 0..<10{line(8,0.27+Double(j)*0.05,0.18,0.28+Double(j)*0.05,0.20)}
        }else{
            for j in 0..<9{line(0,0.16+Double(j)*0.08,0.87,0.18+Double(j)*0.08,0.89)}
            ps[1].move(to:CGPoint(x:w*0.72,y:h*0.80));ps[1].addQuadCurve(to:CGPoint(x:w*0.87,y:h*0.80),control:CGPoint(x:w*0.82,y:h*0.92))
            for j in 0..<5{let x=0.13+Double(j)*0.045,y=0.20+sin(Double(j)*2)*0.025;polygon(2,[.init(x:x,y:y),.init(x:x+0.025,y:y+0.01),.init(x:x+0.035,y:y+0.025),.init(x:x+0.035,y:y-0.005),.init(x:x+0.025,y:y+0.005)])}
            for j in 0..<16{polygon(3,[.init(x:0.14+Double(j)*0.045,y:0.12),.init(x:0.16+Double(j)*0.045,y:0.15),.init(x:0.17+Double(j)*0.045,y:0.12)])}
            for j in 0..<9{ring(4,0.12+Double(j)*0.09,0.82+sin(Double(j)*2)*0.022,Double(2+j%3))}
            line(5,0.25,0.23,0.75,0.23)
            ps[6].addArc(center:CGPoint(x:w*0.50,y:h*0.48),radius:min(w,h)*0.36,startAngle:0.18,endAngle:.pi-0.18,clockwise:false)
            for j in 0..<8{line(7,0.17+Double(j)*0.09,0.18,0.20+Double(j)*0.09,0.17)}
            for j in 0..<8{line(8,0.18+Double(j)*0.09,0.85,0.21+Double(j)*0.09,0.84)}
        }
        for(i,p)in pieces.enumerated(){p.path=ps[i]}
    }
}


/// The retained Ego Strike accent bank is built once, never on a cue/progress
/// frame. The existing song artwork remains separate.
@MainActor private final class BlueLockTypeAccent {
    let root=CALayer()
    private let plate=CAShapeLayer(),frame=CAShapeLayer(),marks=CAShapeLayer(),ring=CAShapeLayer()
    private let rail=CALayer(),cursor=CALayer()
    private var design:BlueLockDesign?
    private var builds=0
    var diagnostics:[String:Any]{["pathBuilds":builds,"design":design?.rawValue ?? "None","visible":!root.isHidden]}
    init(){
        root.bounds=CGRect(x:-500,y:-150,width:1000,height:300)
        for shape in [plate,frame,marks,ring]{shape.lineJoin = .bevel;shape.lineCap = .round;shape.fillColor=nil;root.addSublayer(shape)}
        rail.anchorPoint=CGPoint(x:0,y:0.5);rail.position=CGPoint(x:-300,y:-142);rail.bounds=CGRect(x:0,y:0,width:600,height:3)
        cursor.bounds=CGRect(x:-3,y:-6,width:6,height:12);root.addSublayer(rail);root.addSublayer(cursor)
    }
    func update(design:BlueLockDesign,center:CGPoint,width:CGFloat,height:CGFloat,progress:Double,active:Bool,color:NSColor,ink:NSColor,motion:Double){
        if self.design != design {self.design=design;builds+=1;build()}
        root.position=center;root.transform=CATransform3DMakeScale(width/1000,height/300,1);root.isHidden = !active
        let unit=max(0.3,(width/1000+height/300)/2)
        plate.fillColor=color.withAlphaComponent(0.085).cgColor
        plate.strokeColor=nil
        frame.strokeColor=color.withAlphaComponent(0.78).cgColor;frame.lineWidth=3.2/unit
        marks.strokeColor=ink.withAlphaComponent(0.33).cgColor;marks.lineWidth=1.2/unit
        ring.strokeColor=color.withAlphaComponent(0.25).cgColor;ring.lineWidth=1.2/unit
        let p=max(0,min(1,progress))
        marks.opacity=Float(0.75+sin(p*Double.pi)*0.25*motion)
        rail.backgroundColor=color.withAlphaComponent(0.85).cgColor;rail.bounds.size.width=600*p
        cursor.position=CGPoint(x:-300+600*p,y:-142);cursor.backgroundColor=ink.withAlphaComponent(0.86).cgColor
        cursor.isHidden=false;rail.opacity=1
    }
    private func build(){
        let fill=CGMutablePath(),outline=CGMutablePath(),details=CGMutablePath(),scope=CGMutablePath()
        func line(_ path:CGMutablePath,_ a:CGFloat,_ b:CGFloat,_ c:CGFloat,_ d:CGFloat){path.move(to:CGPoint(x:a,y:b));path.addLine(to:CGPoint(x:c,y:d))}
        func polygon(_ path:CGMutablePath,_ points:[CGPoint]){guard let first=points.first else{return};path.move(to:first);points.dropFirst().forEach{path.addLine(to:$0)};path.closeSubpath()}
        polygon(fill,[.init(x:-495,y:-112),.init(x:-380,y:134),.init(x:492,y:95),.init(x:405,y:-135)])
        line(outline,-480,-100,-385,125);line(outline,-385,125,-95,142);line(outline,130,-137,405,-125);line(outline,405,-125,486,75)
        for side:CGFloat in [-1,1]{for i in 0..<4 {let y=CGFloat(i)*35-55;line(details,side*425,y,side*(492+CGFloat(i)*13),y+40)}}
        line(scope,-130,126,340,101);line(scope,-350,-128,55,-144)
        plate.path=fill;frame.path=outline;marks.path=details;ring.path=scope
        plate.isHidden=fill.isEmpty;frame.isHidden=outline.isEmpty;marks.isHidden=details.isEmpty;ring.isHidden=scope.isEmpty
    }
}
