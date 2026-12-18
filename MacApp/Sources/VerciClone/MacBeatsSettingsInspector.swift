import AppKit
import SwiftUI

/// The application shell and inspector use one spacing rhythm. Native overlay
/// controls keep their own geometry because they also serve the secure space.
enum BeatsAppLayout {
    static let pageInset: CGFloat = 24
    static let pageGap: CGFloat = 24
    static let cardInset: CGFloat = 20
    static let sectionGap: CGFloat = 16
    static let rowGap: CGFloat = 12
    static let iconSide: CGFloat = 24
    static let actionHeight: CGFloat = 32
    static let railInset: CGFloat = 20
    static let railWidth: CGFloat = 316
    static let sidebarWidth: CGFloat = 236
}

struct BeatsSettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) {
            configuration.label.fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.checkbox)
        .frame(minHeight: BeatsAppLayout.actionHeight, alignment: .leading)
    }
}

private struct BeatsPreviewRefinementKey: EnvironmentKey { static let defaultValue = 10 }
extension EnvironmentValues {
    /// Ten cumulative layout reviews; production always uses the final design.
    var beatsPreviewRefinement: Int {
        get { self[BeatsPreviewRefinementKey.self] }
        set { self[BeatsPreviewRefinementKey.self] = min(10, max(1, newValue)) }
    }
}

struct BeatsInspectorFrame<Scene: View>: View {
    let title: String
    let detail: String
    let facts: [(String, String)]
    @ViewBuilder let scene: () -> Scene
    @Environment(\.macBeatsTheme) private var theme
    @Environment(\.beatsPreviewRefinement) private var refinement
    var body: some View {
        VStack(alignment: .leading, spacing: BeatsAppLayout.sectionGap) {
            if refinement >= 2 {
                HStack(spacing: 7) {
                    Circle().fill(Color(nsColor: theme.palette.accent)).frame(width: 5, height: 5)
                    Text("LIVE PREVIEW").beatsFont(9, weight: .bold).tracking(1.2)
                    Spacer()
                    Image(systemName: "eye").beatsFont(11).foregroundStyle(Color(nsColor: theme.palette.muted))
                }
                Text(title).beatsFont(17, weight: theme.design.headingWeight, heading: true)
            }
            scene()
                .clipShape(RoundedRectangle(cornerRadius: refinement >= 3 ? 10 : 0))
                .overlay { if refinement >= 3 { RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: theme.palette.border), lineWidth: 0.8).allowsHitTesting(false) } }
                .accessibilityIdentifier("settings-live-preview-scene")
            if refinement >= 5 {
                ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(fact.0).foregroundStyle(Color(nsColor: theme.palette.muted))
                            .frame(width: 92, alignment: .leading)
                        Text(fact.1).multilineTextAlignment(.trailing).foregroundStyle(Color(nsColor: theme.palette.text))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }.beatsFont(11).fixedSize(horizontal: false, vertical: true)
                }
            }
            if refinement >= 4 {
                Text(detail).beatsFont(10).foregroundStyle(Color(nsColor: theme.palette.muted)).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.padding(BeatsAppLayout.cardInset).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: theme.palette.card), in: RoundedRectangle(cornerRadius: 17))
            .overlay { if refinement >= 9 { RoundedRectangle(cornerRadius: 17).stroke(LinearGradient(colors: [Color(nsColor: theme.palette.accent).opacity(0.45), Color(nsColor: theme.palette.border).opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8).allowsHitTesting(false) } }
            .accessibilityIdentifier("settings-live-preview")
    }
}

/// An actual miniature of the shell's six design decisions, without mounting
/// another app shell, renderer, animation clock, or recursive settings view.
struct BeatsThemeMiniature: View {
    let theme: MacBeatsAppTheme
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 13) {
                BeatsBrandMark(theme: theme).frame(width: 24, height: 24)
                ForEach(0..<4) { index in
                    HStack(spacing: 6) {
                        Image(systemName: index == 1 ? theme.design.navigationMark : ["waveform", "textformat", "display", "slider.horizontal.3"][index]).beatsFont(9)
                        Capsule().fill(Color(nsColor: index == 1 ? theme.palette.accent : theme.palette.muted).opacity(0.65)).frame(width: CGFloat(28 + index * 3), height: 3)
                    }.foregroundStyle(Color(nsColor: theme.palette.accent))
                }
                Spacer(minLength: 0)
            }.padding(13).frame(width: 88).background(Color(nsColor: theme.palette.sidebar))
            VStack(alignment: .leading, spacing: 13) {
                Text(theme.design.name).beatsFont(17, weight: theme.design.headingWeight, heading: true).tracking(theme.design.headingTracking * 0.5)
                HStack(spacing: 5) {
                    ForEach(0..<3) { index in RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: [theme.palette.accent, theme.palette.secondary, theme.palette.text][index])).frame(width: 18, height: 5) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Feel every word").beatsFont(11, weight: .semibold)
                    Capsule().fill(Color(nsColor: theme.palette.muted).opacity(0.4)).frame(height: 3)
                    HStack { Image(systemName: "backward.end.fill"); Image(systemName: "play.fill"); Image(systemName: "forward.end.fill") }.beatsFont(8).foregroundStyle(Color(nsColor: theme.palette.accent))
                }.padding(13).modifier(BeatsThemeCardModifier())
                Spacer(minLength: 0)
            }.padding(15).frame(maxWidth: .infinity).background(BeatsThemeBackdrop(theme: theme))
        }.frame(height: 220).foregroundStyle(Color(nsColor: theme.palette.text)).environment(\.macBeatsTheme, theme)
            .accessibilityElement(children: .ignore).accessibilityLabel("\(theme.rawValue), \(theme.design.name), six coordinated theme details")
    }
}

/// Native progress consumers receive clock samples without invalidating the
/// SwiftUI settings shell. Observers exist only while their preview is visible.
@MainActor final class BeatsPlayerPreviewSource {
    let visibilitySource: LiveLyricsPresentation?
    init(visibilitySource: LiveLyricsPresentation? = nil) { self.visibilitySource = visibilitySource }
    private var latest: LumnDashboardModel?
    private var observers: [UUID: (LumnDashboardModel) -> Void] = [:]
    var observerCount: Int { observers.count }
    func update(_ value: LumnDashboardModel) { latest = value; for receive in Array(observers.values) { receive(value) } }
    func observe(_ receive: @escaping (LumnDashboardModel) -> Void) -> UUID {
        let id = UUID(); observers[id] = receive; if let latest { receive(latest) }; return id
    }
    func remove(_ id: UUID) { observers.removeValue(forKey: id) }
}

struct BeatsPlayerSettingsPreview: NSViewRepresentable {
    let presentation: LockControlsPresentation
    let source: BeatsPlayerPreviewSource
    func makeNSView(context: Context) -> BeatsPlayerSettingsPreviewView { .init() }
    func updateNSView(_ view: BeatsPlayerSettingsPreviewView, context: Context) { view.configure(presentation, source: source) }
    static func dismantleNSView(_ view: BeatsPlayerSettingsPreviewView, coordinator: ()) { view.stop() }
}

struct BeatsDisplaySettingsPreview: View {
    let routing: DisplayRouting
    @Environment(\.macBeatsTheme) private var theme
    var body: some View {
        let topology = DisplayTopology.current()
        VStack(spacing: 16) {
            ForEach(topology.renderDisplays, id: \.id) { display in
                VStack(spacing: 10) {
                    Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display").beatsFont(36, weight: .light).foregroundStyle(Color(nsColor: theme.palette.accent))
                    Text(display.name).beatsFont(11, weight: .semibold)
                    HStack(spacing: 12) {
                        status("Desktop", enabled: topology.resolve(routing.desktop).ids.contains(display.id))
                        status("Lock", enabled: topology.resolve(routing.lockScreen).ids.contains(display.id))
                        status("Lights", enabled: topology.resolve(routing.lights).ids.contains(display.id))
                    }
                }.padding(15).frame(maxWidth: .infinity).background(Color(nsColor: theme.palette.text).opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            }
        }.padding(9)
    }
    private func status(_ name: String, enabled: Bool) -> some View {
        VStack(spacing: 4) { Circle().fill(enabled ? Color(nsColor: theme.palette.accent) : .gray.opacity(0.4)).frame(width: 5, height: 5); Text(name).beatsFont(9) }
    }
}

@MainActor final class BeatsPlayerSettingsPreviewView: BeatsVisiblePreview {
    private let canvas = NSView()
    private let player = MacBeatsLockControlsView(control: { _ in })
    private var presentation: LockControlsPresentation?
    private var source: BeatsPlayerPreviewSource?
    private var observation: UUID?
    override var needsSamplingClock: Bool { false }
    override var visibilitySource: LiveLyricsPresentation? { source?.visibilitySource }
    override init(frame: NSRect) {
        super.init(frame: frame)
        canvas.wantsLayer = true; canvas.layer?.masksToBounds = false
        canvas.addSubview(player); addSubview(canvas)
        setAccessibilityElement(true); setAccessibilityRole(.image); setAccessibilityLabel("Lock-screen player appearance preview")
        setAccessibilityChildren([])
    }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    func configure(_ value: LockControlsPresentation, source: BeatsPlayerPreviewSource) {
        if self.source !== source { if let observation { self.source?.remove(observation) }; observation = nil; self.source = source }
        presentation = value; player.update(value, animated: false)
        synchronizeContentGeometry(); updateVisibility()
    }
    override func layout() { super.layout(); synchronizeContentGeometry(); updateVisibility() }
    override func synchronizeContentGeometry() {
        guard let p = presentation, bounds.width > 0 else { return }
        let logical = NSRect(x: 0, y: 0, width: 348, height: 328)
        let scale = min(bounds.width / logical.width, bounds.height / logical.height)
        canvas.frame = NSRect(x: bounds.midX-logical.width*scale/2, y: bounds.midY-logical.height*scale/2, width: logical.width*scale, height: logical.height*scale)
        canvas.bounds = logical
        let target = LockControlsGeometry.frame(in: logical, safeAreaTop: 0, collapsed: p.collapsed, hidden: p.hidden, lyricMode: p.lyricMode)
        player.frame = NSRect(x: logical.midX-target.width/2, y: logical.midY-target.height/2, width: target.width, height: target.height)
        player.layoutSubtreeIfNeeded()
    }
    override func setRendering(_ enabled: Bool) {
        if enabled, let presentation {
            player.update(presentation, animated: false)
            if observation == nil { observation = source?.observe { [weak self] in self?.updateClock($0) } }
        } else {
            if let observation { source?.remove(observation) }; observation = nil
            player.suspendAnimations()
        }
    }
    private func updateClock(_ music: LumnDashboardModel) {
        guard rendering, let p = presentation else { return }
        // Adapt only the sampled fields. Reconstructing this presentation used
        // to silently drop writing mode whenever the player clock advanced.
        var latest = p
        latest.model = p.model == nil ? nil : music
        latest.positionSampledUptime = music.sampledUptime
        latest.playbackRate = music.playbackRate
        latest.trackIdentifier = music.trackIdentifier
        latest.readingOrigin = music.lyricReadingOrigin
        latest.readingStatus = music.lyricDisplayStatus
        presentation = latest; player.update(latest, animated: false)
    }
    // One player-owned progress clock runs while visible; no second sampler.
    override func tick() {}
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
