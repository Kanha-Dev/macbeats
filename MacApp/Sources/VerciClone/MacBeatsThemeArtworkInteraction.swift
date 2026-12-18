import AppKit
import SwiftUI

enum BeatsNavigationRole: String, CaseIterable, Sendable {
    case none, sidebar, sidebarFooter
    var isSidebar: Bool { self == .sidebar || self == .sidebarFooter }
}
struct BeatsNavigationFeedback: Sendable {
    var role: BeatsNavigationRole = .none
    var eligible: @MainActor @Sendable () -> Bool = { true }
}
private struct BeatsNavigationFeedbackKey: EnvironmentKey { static let defaultValue = BeatsNavigationFeedback() }
private struct BeatsNavigationStateKey: EnvironmentKey { static let defaultValue: @MainActor @Sendable () -> String? = { nil } }
extension EnvironmentValues {
    var beatsNavigationFeedback: BeatsNavigationFeedback {
        get { self[BeatsNavigationFeedbackKey.self] }
        set { self[BeatsNavigationFeedbackKey.self] = newValue }
    }
    var beatsNavigationState: @MainActor @Sendable () -> String? {
        get { self[BeatsNavigationStateKey.self] }
        set { self[BeatsNavigationStateKey.self] = newValue }
    }
}
extension View {
    func beatsNavigationFeedback(_ role: BeatsNavigationRole, eligible: @escaping @MainActor @Sendable () -> Bool = { true }) -> some View {
        environment(\.beatsNavigationFeedback, .init(role: role, eligible: eligible))
    }
}

/// Feedback is opt-in navigation only. Capture geometry before the action can
/// remove its view, then emit only after an actual route change. Eligibility is
/// read at activation, so rapid repeated presses do not depend on a view refresh.
@MainActor enum BeatsThemeActivation {
    static let notification = Notification.Name("MacBeats.themeActivation")
    static func perform(from view: NSView?, theme: MacBeatsAppTheme, feedback: BeatsNavigationFeedback,
                        state: () -> String?, reaction: BeatsActionAnchorBox? = nil, action: () -> Void) {
        guard feedback.role.isSidebar else { action(); return }
        let window = view?.window, rect = view.map { $0.convert($0.bounds, to: nil) }
        let before = state(), eligible = feedback.eligible()
        action()
        guard eligible, theme != .original, before != state(),
              let window, let rect, !BeatsThemeSelectionArtwork.cueBounds(target: rect, role: feedback.role, theme: theme).isEmpty else { return }
        var info: [String: Any] = ["theme": theme, "rect": rect, "role": feedback.role]
        if let reaction { info["reaction"] = reaction }
        NotificationCenter.default.post(name: notification, object: window, userInfo: info)
    }
}

@MainActor final class BeatsActionAnchorBox: ObservableObject {
    weak var view: NSView?
    @Published var pressDepth: CGFloat = 0
}
struct BeatsActionAnchor: NSViewRepresentable {
    let box: BeatsActionAnchorBox
    func makeNSView(context: Context) -> NSView {
        let view = BeatsActionAnchorView(); box.view = view; return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        box.view = view
        view.identifier = .init("beats-action-anchor")
    }
}
private final class BeatsActionAnchorView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// An inert native boundary also makes spatial/accessibility regression tests
/// measure the production hierarchy instead of duplicating layout constants.
struct BeatsWorkspaceBoundary: NSViewRepresentable {
    let identifier: String
    func makeNSView(context: Context) -> NSView { BeatsActionAnchorView() }
    func updateNSView(_ view: NSView, context: Context) { view.identifier = .init(identifier); view.setAccessibilityElement(false) }
}

/// Wrap the action, rather than a gesture: mouse, Space/Return, keyboard
/// shortcuts and accessibility all keep Button's ordinary activation semantics.
struct BeatsActionButtonStyle: PrimitiveButtonStyle {
    let theme: MacBeatsAppTheme
    var plain = false
    func makeBody(configuration: Configuration) -> some View {
        BeatsActionButton(configuration: configuration, theme: theme, plain: plain)
    }
}
private struct BeatsActionButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    let theme: MacBeatsAppTheme
    let plain: Bool
    @StateObject private var anchor = BeatsActionAnchorBox()
    @Environment(\.beatsNavigationFeedback) private var feedback
    @Environment(\.beatsNavigationState) private var navigationState
    @ViewBuilder var body: some View {
        let button = Button(role: configuration.role) {
            BeatsThemeActivation.perform(from: feedback.role.isSidebar ? anchor.view : nil, theme: theme,
                feedback: feedback, state: navigationState, reaction: feedback.role.isSidebar ? anchor : nil) { configuration.trigger() }
        } label: { configuration.label }
        if feedback.role.isSidebar {
          styled(button)
            .modifier(BeatsSidebarReactionModifier(theme: theme, depth: anchor.pressDepth))
        } else { styled(button) }
    }
    @ViewBuilder private func styled<Label: View>(_ button: Button<Label>) -> some View {
        if plain {
            if feedback.role == .none { button.buttonStyle(.plain) }
            else { button.buttonStyle(.plain).background(BeatsActionAnchor(box: anchor).allowsHitTesting(false)) }
        } else {
            if feedback.role == .none { button.buttonStyle(BeatsThemedButtonStyle(theme: theme)) }
            else { button.buttonStyle(BeatsThemedButtonStyle(theme: theme)).background(BeatsActionAnchor(box: anchor).allowsHitTesting(false)) }
        }
    }
}

/// One naturally shaped accessible Text; artwork never deforms its letters.
struct BeatsSidebarTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View { Text(title) }
}

/// Shared by the live row and native sampling fixtures, including the actual
/// perspective transform. Only finite theme events change the scalar input.
struct BeatsSidebarReactionModifier: ViewModifier {
    let theme: MacBeatsAppTheme
    let depth: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        let pose = BeatsSidebarReaction.pose(theme: theme)
        content
            .scaleEffect(x: 1 + depth * pose.scale.width, y: 1 + depth * pose.scale.height, anchor: pose.anchor)
            .offset(x: depth * pose.offset.width, y: depth * pose.offset.height)
            .rotationEffect(.degrees(Double(depth) * pose.rotation), anchor: pose.anchor)
            .rotation3DEffect(.degrees(Double(depth) * pose.pitch), axis: (x: 1, y: 0, z: 0), anchor: pose.anchor, perspective: 0.3)
            .rotation3DEffect(.degrees(Double(depth) * pose.yaw), axis: (x: 0, y: 1, z: 0), anchor: pose.anchor, perspective: 0.3)
            .animation(reduceMotion ? nil : .interpolatingSpring(stiffness: pose.stiffness, damping: pose.damping), value: depth)
    }
}

/// Each impact publishes only contact/recovery on its own row. The scene/root
/// never publishes per-frame state, and the layout footprint stays fixed.
@MainActor enum BeatsSidebarReaction {
    struct Pose {
        var scale: CGSize; var offset: CGSize; var rotation: Double
        var pitch: Double = 0; var yaw: Double = 0
        var stiffness: Double = 580; var damping: Double = 23
        var recoveryDelay: Double = 0.11
        var anchor: UnitPoint = .trailing
    }
    static func pose(theme: MacBeatsAppTheme) -> Pose {
        switch theme {
        case .spiderman: return .init(scale:.init(width:-0.030,height:-0.065),offset:.init(width:0,height:0.40),rotation:0,stiffness:1100,damping:18,recoveryDelay:0.08)
        case .superman: return .init(scale: .init(width: 0.008, height: -0.018), offset: .init(width: 1.2, height: -0.4), rotation: -0.16, pitch: -0.2, yaw: 0.6, stiffness: 440, damping: 21)
        case .naruto: return .init(scale: .init(width: -0.018, height: -0.035), offset: .init(width: -3.4, height: 1.8), rotation: 0.65, pitch: 2.2, yaw: -1.6, stiffness: 1700, damping: 18, recoveryDelay: 0.055)
        case .fullmetalAlchemist: return .init(scale: .init(width: 0.008, height: -0.035), offset: .zero, rotation: 0)
        case .blueLock: return .init(scale: .init(width: -0.055, height: -0.02), offset: .init(width: 4.8, height: -0.8), rotation: -1.1, pitch: 0.5, yaw: -3, stiffness: 640, damping: 14, recoveryDelay: 0.16)
        case .haikyuu:
            let p = BeatsSportsClickArtwork.hinataProfile
            return .init(scale:p.scale,offset:p.offset,rotation:p.rotation,pitch:p.pitch,yaw:p.yaw,
                stiffness:p.stiffness,damping:p.damping,recoveryDelay:p.recoveryDelay,anchor:.init(x:p.anchor.x,y:p.anchor.y))
        case .constellation: return .init(scale: .init(width: 0.008, height: -0.012), offset: .init(width: 0, height: 0.5), rotation: 0)
        case .visual: return .init(scale: .init(width: 0.004, height: -0.025), offset: .zero, rotation: -0.2)
        default: return .init(scale: .zero, offset: .zero, rotation: 0)
        }
    }
    static func recoveryProgress(theme: MacBeatsAppTheme, contact: Double) -> Double {
        min(0.94, contact + pose(theme: theme).recoveryDelay)
    }
}

struct BeatsThemeActivationLayer: NSViewRepresentable {
    let enabled: Bool
    @Environment(\.macBeatsTheme) private var theme
    func makeNSView(context: Context) -> BeatsThemeActivationView { BeatsThemeActivationView(frame: .zero) }
    func updateNSView(_ view: BeatsThemeActivationView, context: Context) { view.configure(enabled: enabled, theme: theme) }
    static func dismantleNSView(_ view: BeatsThemeActivationView, coordinator: ()) { view.configure(enabled: false) }
}

/// At most one short-lived display-linked clock for the entire window. A new press
/// replaces the previous pulse, and hidden/occluded windows release it.
@MainActor final class BeatsThemeActivationView: NSView {
    static let duration: Double = 0.86
    static func duration(for theme: MacBeatsAppTheme) -> Double {
        switch theme {
        case .spiderman: BeatsSpiderWebArtwork.duration
        case .haikyuu: BeatsSportsClickArtwork.hinataProfile.duration
        default: duration
        }
    }
    private(set) var enabled = false
    private var configuredTheme: MacBeatsAppTheme?
    private(set) var activationCount = 0
    private(set) var effectTheme: MacBeatsAppTheme = .original
    private(set) var progress: Double = 1
    private(set) var targetRect = CGRect.zero
    private(set) var role: BeatsNavigationRole = .sidebar
    private(set) var revision = 5
    private weak var reactionTarget: BeatsActionAnchorBox?
    private(set) var contactDelivered = false
    private(set) var recoveryDelivered = false
    private var startedAt = 0.0
    nonisolated(unsafe) private var timer: BeatsDisplayFrameClock?
    var animationRunning: Bool { timer != nil }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override init(frame: NSRect) {
        super.init(frame: frame); setAccessibilityElement(false)
        NotificationCenter.default.addObserver(self, selector: #selector(activated), name: BeatsThemeActivation.notification, object: nil)
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                     NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged), name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(visibilityChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { nil }
    deinit {
        timer?.invalidate(); NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
    func configure(enabled: Bool, theme: MacBeatsAppTheme? = nil) {
        if let theme, configuredTheme != theme { clear(); configuredTheme = theme }
        self.enabled = enabled; if !enabled { clear() }
    }
    static func permitsMotion(enabled: Bool, attached: Bool, visible: Bool, active: Bool, reduceMotion: Bool) -> Bool {
        enabled && attached && visible && active && !reduceMotion
    }
    private var permitsMotion: Bool {
        Self.permitsMotion(enabled: enabled, attached: window != nil,
            visible: window?.isVisible == true && window?.occlusionState.contains(.visible) == true && !isHiddenOrHasHiddenAncestor,
            active: NSApp.isActive, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    @objc private func activated(_ note: Notification) {
        guard let sourceWindow = note.object as? NSWindow, sourceWindow === window,
              let theme = note.userInfo?["theme"] as? MacBeatsAppTheme,
              let rect = note.userInfo?["rect"] as? CGRect,
              let role = note.userInfo?["role"] as? BeatsNavigationRole, permitsMotion else { return }
        activate(theme: theme, rect: convert(rect, from: nil), role: role,
                 reaction: note.userInfo?["reaction"] as? BeatsActionAnchorBox)
    }
    private func activate(theme: MacBeatsAppTheme, rect: CGRect, role: BeatsNavigationRole, reaction: BeatsActionAnchorBox?) {
        guard theme != .original, role.isSidebar else { return }
        clear(); effectTheme = theme; targetRect = rect; self.role = role
        revision = BeatsThemeSelectionArtwork.selectedRevision(for: theme)
        reactionTarget = reaction; contactDelivered = false; recoveryDelivered = false
        progress = 0; activationCount += 1
        startedAt = ProcessInfo.processInfo.systemUptime; needsDisplay = true
        timer = BeatsDisplayFrameClock(view: self) { [weak self] clock in
            guard let self else { clock.invalidate(); return }
            self.advance()
        }
    }
    private func advance() {
        guard permitsMotion else { clear(); return }
        progress = min(1, (ProcessInfo.processInfo.systemUptime - startedAt) / Self.duration(for: effectTheme))
        updateReaction(at: progress)
        if progress >= 1 { clear() } else { needsDisplay = true }
    }
    /// Native fixtures sample exactly the same vector path without a live clock.
    func render(theme: MacBeatsAppTheme, rect: CGRect, progress: Double, role: BeatsNavigationRole = .sidebar, revision: Int = 5) {
        clear(); effectTheme = theme; targetRect = rect; self.role = role; self.revision = min(5,max(1,revision)); self.progress = min(1, max(0, progress)); needsDisplay = true
    }
    func updateReaction(at progress: Double) {
        let contact = BeatsThemeSelectionArtwork.contactProgress(for: effectTheme)
        if !contactDelivered && progress >= contact {
            contactDelivered = true; reactionTarget?.pressDepth = 1
        }
        if !recoveryDelivered && progress >= BeatsSidebarReaction.recoveryProgress(theme: effectTheme, contact: contact) {
            recoveryDelivered = true; reactionTarget?.pressDepth = 0
        }
    }
    func clear() {
        timer?.invalidate(); timer = nil
        if let reactionTarget, reactionTarget.pressDepth != 0 { reactionTarget.pressDepth = 0 }
        reactionTarget = nil
        contactDelivered = false; recoveryDelivered = false; progress = 1; needsDisplay = true
    }
    @objc private func visibilityChanged() { if !permitsMotion { clear() } }
    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed && progress < 1 { clear() }
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { clear() } }
    override func viewDidHide() { super.viewDidHide(); clear() }
    override func draw(_ dirtyRect: NSRect) {
        guard enabled, progress < 1, effectTheme != .original, let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState(); defer { context.restoreGState() }; context.clip(to: bounds)
        BeatsThemeSelectionArtwork.draw(context: context, theme: effectTheme, target: targetRect, progress: progress, role: role, revision: revision)
    }
}

/// Local artwork may extend into the empty right rail. Reverse-wound central
/// holes preserve the selected dot and footer chevron with nonzero fill.
@MainActor enum BeatsThemeSelectionArtwork {
    static let reviewNames = ["Recognizable gesture", "Anticipation", "Material and follow-through", "Contact and recovery", "Resolved character and impact"]
    static func selectedRevision(for theme: MacBeatsAppTheme) -> Int { theme == .spiderman ? 1 : 5 }
    static func contactProgress(for theme: MacBeatsAppTheme) -> Double {
        switch theme {
        case .spiderman: BeatsSpiderWebArtwork.contactPhase
        case .superman, .naruto: BeatsHeroClickArtwork.impactProgress(for: theme)
        case .blueLock, .haikyuu: BeatsSportsClickArtwork.contactPhase(theme: theme, revision: selectedRevision(for: theme))
        default: 0.52
        }
    }
    static func cueBounds(target: CGRect, role: BeatsNavigationRole, theme: MacBeatsAppTheme? = nil) -> CGRect {
        guard role.isSidebar, target.width >= 150, target.height >= 30 else { return .zero }
        if theme == .spiderman {return .init(x:target.maxX-44,y:target.minY-3,width:52,height:target.height+6)}
        if theme == .haikyuu {return .init(x:target.maxX-78,y:target.midY-24,width:86,height:48)}
        if role == .sidebarFooter {
            return .init(x: target.maxX-53, y: target.minY+2, width: 31, height: min(19,target.height*0.35))
        }
        return .init(x: target.maxX-72, y: target.midY-14, width: 54, height: 28)
    }
    static func artworkClipPath(target:CGRect,role:BeatsNavigationRole,theme:MacBeatsAppTheme)->CGPath {
        let zone=cueBounds(target:target,role:role,theme:theme),path=CGMutablePath()
        guard !zone.isEmpty else {return path}
        path.move(to:.init(x:zone.minX,y:zone.minY));path.addLine(to:.init(x:zone.maxX,y:zone.minY));path.addLine(to:.init(x:zone.maxX,y:zone.maxY));path.addLine(to:.init(x:zone.minX,y:zone.maxY));path.closeSubpath()
        if theme == .spiderman || theme == .haikyuu {
            if role == .sidebarFooter {
                let hole = theme == .haikyuu
                    ? CGRect(x:target.maxX-26,y:target.midY-10,width:20,height:20)
                    : CGRect(x:target.maxX-23,y:target.midY-8,width:15,height:16)
                path.move(to:.init(x:hole.minX,y:hole.minY));path.addLine(to:.init(x:hole.minX,y:hole.maxY));path.addLine(to:.init(x:hole.maxX,y:hole.maxY));path.addLine(to:.init(x:hole.maxX,y:hole.minY));path.closeSubpath()
            } else {
                let x=target.maxX-13,y=target.midY,r:CGFloat=theme == .haikyuu ? 6:4.5,k:CGFloat=0.5522847498307936
                path.move(to:.init(x:x+r,y:y))
                path.addCurve(to:.init(x:x,y:y-r),control1:.init(x:x+r,y:y-k*r),control2:.init(x:x+k*r,y:y-r))
                path.addCurve(to:.init(x:x-r,y:y),control1:.init(x:x-k*r,y:y-r),control2:.init(x:x-r,y:y-k*r))
                path.addCurve(to:.init(x:x,y:y+r),control1:.init(x:x-r,y:y+k*r),control2:.init(x:x-k*r,y:y+r))
                path.addCurve(to:.init(x:x+r,y:y),control1:.init(x:x+k*r,y:y+r),control2:.init(x:x+r,y:y+k*r));path.closeSubpath()
            }
        }
        return path
    }
    static func draw(context c: CGContext, theme: MacBeatsAppTheme, target: CGRect, progress: Double,
                     role: BeatsNavigationRole = .sidebar, revision: Int = 5) {
        let zone = cueBounds(target: target, role: role, theme: theme)
        guard theme != .original, !zone.isEmpty, progress.isFinite, progress > 0, progress < 1 else { return }
        let t = CGFloat(progress)
        func ease(_ x: CGFloat) -> CGFloat { let u=min(1,max(0,x));return u*u*(3-2*u) }
        let fade = ease(t/0.08)*ease((1-t)/0.16)
        c.saveGState();defer{c.restoreGState()}
        c.addPath(artworkClipPath(target: target, role: role, theme: theme)); c.clip()
        c.translateBy(x:zone.minX,y:zone.minY)
        if theme == .spiderman {
            BeatsSpiderWebArtwork.draw(context:c,size:zone.size,progress:progress,referenceRadius:BeatsSpiderWebArtwork.referenceRadius(targetWidth:target.width),role:role)
            return
        }
        c.setAlpha(fade)
        switch theme {
        case .superman, .naruto: BeatsHeroClickArtwork.draw(context:c,theme:theme,size:zone.size,progress:progress,revision:revision)
        case .blueLock, .haikyuu: BeatsSportsClickArtwork.draw(context:c,theme:theme,size:zone.size,progress:progress,revision:revision)
        default: BeatsArcaneClickArtwork.draw(context:c,theme:theme,size:zone.size,progress:progress,revision:revision)
        }
    }
}
