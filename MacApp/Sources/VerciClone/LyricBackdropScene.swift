import AppKit
import QuartzCore

/// One final retained art bank is sampled by the caller's existing motif clock.
/// No timer, display link, task, font, image or hit target is created here.
@MainActor final class LyricBackdropScene {
    let root = CALayer()
    private var layers: [CAShapeLayer] = []
    private let mask = CAShapeLayer()
    private(set) var visibleLayers = 0
    private(set) var staticConfigurationUpdates = 0
    private(set) var maskRebuilds = 0
    var retainedLayerCount: Int { layers.count }
    var diagnostics: [String: Any] {
        ["finalScene": true, "visibleLayers": visibleLayers, "retainedLayers": retainedLayerCount,
         "legacyOpacity": legacyOpacity, "artwork": geometryStyle.map(LyricBackdropArtwork.identity(for:)) ?? "None",
         "staticConfigurationUpdates": staticConfigurationUpdates, "maskRebuilds": maskRebuilds]
    }
    private(set) var legacyOpacity: Float = 1
    private var geometryStyle: LyricVisualStyle?
    private var geometrySize: CGSize?
    private var geometry: [LyricBackdropArtwork.Mark] = []
    private var configuredScale: CGFloat?
    private var configuredPalette: [NSColor] = []
    private var paletteInputColors: [NSColor] = []
    private var lastProtectedRects: [CGRect]?
    private var maskSize: CGSize?
    private var previousPoses: [LyricBackdropArtwork.Pose?] = []

    init() {
        root.mask = mask
        mask.fillRule = .evenOdd
        mask.fillColor = NSColor.white.cgColor
        root.isHidden = true
        root.masksToBounds = true
    }

    func update(_ state: LyricRenderState, size: CGSize, time: Double, scale: CGFloat, protectedRects: [CGRect], sample: Bool) {
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        legacyOpacity = LyricBackdropArtwork.replacesLegacy(for: state.style) ? 0 : 1
        let bounds = CGRect(origin: .zero, size: size)
        if root.frame != bounds { root.frame = bounds }
        if root.contentsScale != scale { root.contentsScale = scale }
        root.isHidden = !LyricBackdropArtwork.supports(state.style)
        updateMask(size: size, protectedRects: protectedRects)

        let styleChanged = geometryStyle != state.style
        let geometryChanged = styleChanged || geometrySize != size
        if geometryChanged {
            geometry = LyricBackdropArtwork.geometry(style: state.style, size: size)
            geometryStyle = state.style
            geometrySize = size
        }
        let inputs = [state.primary, state.highlight, state.secondary]
        let paletteChanged = styleChanged || paletteInputColors.count != inputs.count || !zip(paletteInputColors, inputs).allSatisfy { $0.isEqual($1) }
        if paletteChanged {
            configuredPalette = LyricBackdropArtwork.palette(style: state.style, primary: state.primary, accent: state.highlight, secondary: state.secondary)
            paletteInputColors = inputs
        }
        let needsConfiguration = geometryChanged || paletteChanged || configuredScale != scale
        if needsConfiguration {
            configuredScale = scale
            staticConfigurationUpdates += 1
        }
        while layers.count < geometry.count {
            let layer = CAShapeLayer()
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.allowsEdgeAntialiasing = true
            root.addSublayer(layer)
            layers.append(layer)
            previousPoses.append(nil)
        }
        visibleLayers = 0
        for (index, layer) in layers.enumerated() {
            layer.isHidden = index >= geometry.count || root.isHidden
            guard index < geometry.count else { continue }
            let mark = geometry[index]
            if needsConfiguration {
                let color = configuredPalette[mark.role % configuredPalette.count]
                layer.path = mark.path
                layer.contentsScale = scale * 2
                layer.rasterizationScale = scale
                layer.lineWidth = max(0.006, 0.9 / max(1, mark.radius))
                layer.strokeColor = color.cgColor
                layer.fillColor = mark.filled ? color.withAlphaComponent(mark.kind.hasPrefix("puzzle") ? 0.16 : 0.10).cgColor : nil
            }
            let pose = LyricBackdropArtwork.pose(mark, time: time, intensity: reduced ? 0 : state.animationIntensity)
            if needsConfiguration || previousPoses[index] != pose {
                layer.position = pose.position
                layer.opacity = pose.opacity
                layer.strokeEnd = pose.strokeEnd
                let radius = mark.radius * pose.scale, c = cos(pose.rotation), s = sin(pose.rotation)
                layer.setAffineTransform(.init(a: c * radius * pose.scaleX, b: s * radius * pose.scaleX,
                                              c: radius * (c * pose.shear - s * pose.scaleY),
                                              d: radius * (s * pose.shear + c * pose.scaleY), tx: 0, ty: 0))
                previousPoses[index] = pose
            }
            if !layer.isHidden { visibleLayers += 1 }
        }
    }

    private func updateMask(size: CGSize, protectedRects: [CGRect]) {
        // Compare the exact moving glyph rectangles; never quantize their mask.
        // Static lyric frames then reuse the retained path instead of rebuilding
        // and merging the same exclusion geometry on every motif tick.
        guard maskSize != size || lastProtectedRects != protectedRects else { return }
        maskSize = size
        lastProtectedRects = protectedRects
        maskRebuilds += 1
        let bounds = CGRect(origin: .zero, size: size), cut = CGMutablePath()
        cut.addRect(bounds)
        var cuts: [CGRect] = []
        for rect in protectedRects where !rect.isEmpty && !rect.isNull {
            var merged = rect.insetBy(dx: -10 * max(0.1, size.width / 1600), dy: -8 * max(0.1, size.width / 1600)).intersection(bounds)
            guard !merged.isEmpty && !merged.isNull else { continue }
            var index = 0
            while index < cuts.count {
                if cuts[index].intersects(merged) { merged = merged.union(cuts.remove(at: index)); index = 0 }
                else { index += 1 }
            }
            cuts.append(merged)
        }
        for rect in cuts { cut.addRoundedRect(in: rect, cornerWidth: 4, cornerHeight: 4) }
        mask.frame = bounds
        mask.path = cut
    }
}
