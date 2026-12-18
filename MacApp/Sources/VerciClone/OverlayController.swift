import AppKit
import QuartzCore

/// Per-display unlocked immersive inputs share the same song clock and native
/// presentation path as the lock scene, with independent appearance and controls.
struct DisplayLyricModeSurface {
    var state: LyricRenderState?
    var controls: LockControlsPresentation
    var ambient: AmbientRenderState?
    var lyricsVisible: Bool
    var lightsVisible: Bool
    /// Normalized lock-screen region used only for the preferred vertical
    /// lyric focus. Full-screen mode still uses its complete safe canvas.
    var preferredLyricRegion: NSRect? = nil
}

@MainActor
final class OverlayController {
    struct Surface {
        let panel: NSPanel
        let renderer: LyricRendererView
        let lyricContainer: NSView
        let backdrop: ListeningBackdropView
        let lyricModeView: MacBeatsLyricModeView
        let modeTransition: LockModeSurfaceTransition
        let light: AmbientLightView
        let controls: MacBeatsLockControlsView
        let controlsHost: MacBeatsControlsHostingView
        let controlsPanel: NSPanel
        var screen: NSScreen
        var descriptor: DisplayDescriptor
        let displayID: String
        let lockSpaceAttached: Bool
    }
    private var surfaces: [Surface] = []
    private let lockSpace: any LockScreenSpaceManaging
    private let topologyProvider: @MainActor () -> DisplayTopology
    private let screenProvider: @MainActor (String) -> NSScreen?
    private let presentsWindows: Bool
    private let usesLockIntegration: Bool
    private let animationClock: @MainActor () -> TimeInterval
    private let automaticallyAnimates: Bool
    private let allowsUnpresentedAnimations: Bool
    private var lastTopology: DisplayTopology?
    private var pendingDisplayRefresh: Timer?
    private var reconcilingDisplays = false
    private var displayRouting: DisplayRouting?
    private var state: LyricRenderState?
    private var visible = false
    private var preview = false
    private var disabled: Set<String> = []
    private var ambient: AmbientRenderState?
    private var ambientByDisplay: [String: AmbientRenderState] = [:]
    private var ambientVisible = false
    private var player: LumnDashboardModel?
    private var styleSwitcher: String?
    private var lockControls: LockControlsPresentation?
    private var darkBackdrop = false
    private var lyricMode = false
    private var lyricRegion: NSRect?
    // One retained cue per live display, only while its opacity is retiring.
    private var retainedLyrics: [String: LyricRenderState] = [:]
    private var retainedBackdrop: Set<String> = []
    private var retainedModeArtwork: [String: NSImage] = [:]
    private var retainedModeControls: [String:LockControlsPresentation] = [:]
    private var retainedImmersiveViewport: [String:NSRect] = [:]
    private var retainedViewportCanvas: [String:NSSize] = [:]
    private var displayLyricModes: [String:DisplayLyricModeSurface] = [:]
    private var playbackActive = true
    var retainedLyricStateCount: Int { retainedLyrics.count }
    var retainedModeArtworkCount: Int { retainedModeArtwork.count }
    private(set) var createdSurfaceCount = 0
    private(set) var updateCount = 0
    private(set) var maximumUpdateMilliseconds = 0.0
    private(set) var isLocked = false
    var lockChanged: (() -> Void)?
    var topologyChanged: ((DisplayTopology) -> Void)?
    var control: ((String) -> Void)?
    var displayControl: ((String,String) -> Void)?
    var lockSupportAvailable: Bool { lockSpace.available }
    var displayTopology: DisplayTopology {lastTopology ?? topologyProvider()}
    var opaquePreviewCoverage: [CGRect] {
        surfaces.compactMap { surface in
            guard surface.panel.isVisible, !surface.lyricModeView.isHidden,
                  surface.lyricModeView.transitionBackgroundOpacity >= 0.999 else { return nil }
            return surface.panel.frame
        }
    }
    var qualityDiagnostics: [[String: Any]] {
        surfaces.map { surface in
            var report = surface.renderer.qualityDiagnostics
            report["displayID"] = surface.displayID
            report["displayName"] = surface.descriptor.name
            report["scale"] = surface.descriptor.scale
            report["persistentIdentity"] = surface.descriptor.identityIsPersistent
            report["windowNumber"] = surface.panel.windowNumber
            report["frame"] = ["x":surface.panel.frame.minX,"y":surface.panel.frame.minY,"width":surface.panel.frame.width,"height":surface.panel.frame.height]
            let routes = resolvedRoutes()
            report["lyricsTarget"] = (isLocked ? routes.lockScreen : routes.desktop).contains(surface.displayID)
            report["lightsTarget"] = routes.lights.contains(surface.displayID)
            report["lockTarget"] = routes.lockScreen.contains(surface.displayID)
            report["visible"] = surface.panel.isVisible && !surface.renderer.isHidden
            report["locked"] = isLocked
            report["lockSpaceAttached"] = surface.lockSpaceAttached
            report["lockSpaceManaged"] = usesLockIntegration
            report["lyricMode"] = surface.lyricModeView.active
            report["selectedLyricMode"] = isLocked ? lyricMode : displayLyricModes[surface.displayID] != nil
            report["unlockedLyricMode"] = !isLocked && displayLyricModes[surface.displayID] != nil
            report["playbackActive"] = playbackActive
            report["surfaceCreations"] = createdSurfaceCount
            report["overlayUpdates"] = updateCount
            report["maximumOverlayUpdateMs"] = maximumUpdateMilliseconds
            report["retainedLyricStates"] = retainedLyrics.count
            report["retainedModeArtworks"] = retainedModeArtwork.count
            report["retainedModePresentations"] = retainedModeControls.count
            report["presentedLyricStyle"] = retainedLyrics[surface.displayID]?.style.rawValue ?? ""
            report["modeWallpaper"] = surface.lyricModeView.currentPresentation?.wallpaper.rawValue ?? ""
            report["modeClockStyle"] = surface.lyricModeView.resolvedClockStyle.rawValue
            report["lyricVisibilityOpacity"] = surface.modeTransition.lyricOpacity
            report["lightVisibilityOpacity"] = surface.modeTransition.lightOpacity
            report["lyricModeClockRunning"] = surface.lyricModeView.clockTickRunning
            report["lyricModeClockContentUpdates"] = surface.lyricModeView.clockContentUpdateCount
            report["lyricModeWallpaperImageRequests"] = surface.lyricModeView.wallpaperImageRequestCount
            report["lyricModeWallpaperCacheHits"] = surface.lyricModeView.wallpaperImageCacheHitCount
            report["lyricModeWallpaperImageLoading"] = surface.lyricModeView.wallpaperImageLoading
            report["lyricModeWallpaperStyleFallback"] = surface.lyricModeView.wallpaperUsingStyleFallback
            report["lyricModeMotionRunning"] = surface.lyricModeView.animationRunning
            report["lyricModeContent"] = surface.lyricModeView.contentDiagnostics
            report["lyricModeTransition"] = ["progress": surface.modeTransition.progress, "running": surface.modeTransition.running,
                "clockRunning": surface.modeTransition.animationClockRunning, "captures": surface.modeTransition.retainedCaptureCount,
                "captureCount": surface.modeTransition.captureCount, "capturedCueIndex": surface.modeTransition.capturedCueIndex ?? -1,
                "liveCueIndex": surface.modeTransition.liveCueIndex ?? -1, "liveOpacity": surface.modeTransition.liveOpacity,
                "outgoingOpacity": surface.modeTransition.outgoingOpacity, "handoffDeadline": surface.modeTransition.captureDeadline ?? 0, "backgroundOpacity": surface.lyricModeView.transitionBackgroundOpacity,
                "clockOpacity": surface.lyricModeView.transitionClockOpacity, "sampleFrames": surface.modeTransition.sampledFrames,
                "maxSampleMs": surface.modeTransition.maxSampleMilliseconds,"costs":surface.modeTransition.phaseCostDiagnostics] as [String: Any]
            let viewport = surface.modeTransition.visualFrame
            report["lyricRegion"] = ["x":viewport.minX,"y":viewport.minY,"width":viewport.width,"height":viewport.height]
            report["lockProgressAnimating"] = surface.controls.progressAnimationRunning
            report["ambient"] = surface.light.qualityDiagnostics
            report["lockControlsVisible"] = surface.controlsPanel.isVisible && !surface.controls.isShowingRestore
            report["lockControlsRestoreVisible"] = surface.controlsPanel.isVisible && surface.controls.isShowingRestore
            let card = surface.controlsHost.globalCardFrame
            report["lockControlsFrame"] = ["x":card.minX,"y":card.minY,"width":card.width,"height":card.height]
            report["lockControlsWindowFrame"] = ["x":surface.controlsPanel.frame.minX,"y":surface.controlsPanel.frame.minY,
                "width":surface.controlsPanel.frame.width,"height":surface.controlsPanel.frame.height]
            report["controlsWindowNumber"] = surface.controlsPanel.windowNumber
            report["canvasWindowLevel"] = surface.panel.level.rawValue
            report["controlsWindowLevel"] = surface.controlsPanel.level.rawValue
            let siblings = surface.panel.contentView?.subviews ?? []
            report["clockAboveLyricArtwork"] = surface.lyricModeView.clockForegroundView.superview === surface.lyricContainer.superview &&
                (siblings.firstIndex(of: surface.lyricModeView.clockForegroundView) ?? -1) > (siblings.firstIndex(of: surface.lyricContainer) ?? Int.max)
            report["controlsWindowFrameWrites"] = (surface.controlsPanel as? MacBeatsControlsPanel)?.frameWriteCount ?? 0
            report["controlsPointerMonitors"] = (surface.controlsPanel as? MacBeatsControlsPanel)?.pointerMonitorsRunning ?? false
            report["controlsModeProgress"] = surface.modeTransition.controlsModeProgress
            report["controlsCollapsedProgress"] = surface.modeTransition.controlsCollapsedProgress
            report["controlsHiddenProgress"] = surface.modeTransition.controlsHiddenProgress
            report["lockWritingControl"] = surface.controls.writingControlDiagnostics
            return report
        }
    }

    init(topologyProvider: @escaping @MainActor () -> DisplayTopology = { DisplayTopology.current() },
         screenProvider: @escaping @MainActor (String) -> NSScreen? = { DisplayTopology.screen(for: $0) },
         observeDisplays: Bool = true, presentsWindows: Bool = true, usesLockIntegration: Bool = true,
         lockSpace: (any LockScreenSpaceManaging)? = nil,
         animationClock: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         automaticallyAnimates: Bool = true, allowsUnpresentedAnimations: Bool = false) {
        self.topologyProvider = topologyProvider; self.screenProvider = screenProvider
        self.presentsWindows = presentsWindows; self.usesLockIntegration = usesLockIntegration
        self.animationClock = animationClock; self.automaticallyAnimates = automaticallyAnimates
        self.allowsUnpresentedAnimations = allowsUnpresentedAnimations
        self.lockSpace = lockSpace ?? LockScreenSpace()
        if observeDisplays {
            NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(surfaceBackingChanged(_:)), name: NSWindow.didChangeBackingPropertiesNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(surfaceBackingChanged(_:)), name: NSWindow.didChangeScreenNotification, object: nil)
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displaysChanged), name: NSWorkspace.didWakeNotification, object: nil)
            let center = DistributedNotificationCenter.default()
            center.addObserver(self, selector: #selector(locked), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
            center.addObserver(self, selector: #selector(unlocked), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        }
        rebuild()
    }
    static func displayID(_ screen: NSScreen) -> String { DisplayTopology.stableID(for:screen) }
    @objc private func locked() { transition(toLocked: true) }
    @objc private func unlocked() { transition(toLocked: false) }
    func transition(toLocked locked: Bool) {
        guard isLocked != locked else { return }
        isLocked = locked
        // The coordinator resolves the new appearance in lockChanged. Do not show
        // the previous presentation while the replacement lock-space is attached.
        state = nil
        darkBackdrop = false
        lyricMode = false
        lyricRegion = nil
        player = nil
        styleSwitcher = nil
        lockControls = nil
        ambient = nil
        ambientVisible = false
        rebuild(force:true)
        lockChanged?()
    }
    @objc private func displaysChanged() {
        DisplayTopology.invalidate()
        pendingDisplayRefresh?.invalidate()
        let timer = Timer(timeInterval:0.12,repeats:false) { [weak self] _ in
            MainActor.assumeIsolated { self?.pendingDisplayRefresh = nil; self?.rebuild() }
        }
        RunLoop.main.add(timer,forMode:.common); pendingDisplayRefresh = timer
    }
    @objc private func surfaceBackingChanged(_ notification: Notification) {
        guard !reconcilingDisplays, let window = notification.object as? NSWindow,
              surfaces.contains(where: { $0.panel === window || $0.controlsPanel === window }) else { return }
        displaysChanged()
    }
    /// Explicit refresh also supports deterministic, non-presenting fixtures.
    func refreshDisplays() { DisplayTopology.invalidate(); rebuild() }
    private func retire(_ surface: Surface) {
        surface.renderer.setRenderingEnabled(false); surface.light.setRenderingEnabled(false)
        surface.controls.suspendAnimations()
        surface.modeTransition.stop()
        surface.lyricModeView.update(active:false,theme:nil,artwork:nil,displayScale:surface.descriptor.scale,animated:false)
        retainedLyrics.removeValue(forKey:surface.displayID); retainedBackdrop.remove(surface.displayID)
        retainedModeArtwork.removeValue(forKey:surface.displayID)
        retainedModeControls.removeValue(forKey:surface.displayID)
        retainedImmersiveViewport.removeValue(forKey:surface.displayID)
        retainedViewportCanvas.removeValue(forKey:surface.displayID)
        surface.panel.orderOut(nil); surface.controlsPanel.orderOut(nil)
        if usesLockIntegration { lockSpace.detach(surface.panel); lockSpace.detach(surface.controlsPanel) }
        surface.panel.close(); surface.controlsPanel.close()
    }
    private func canvasFrame(for descriptor: DisplayDescriptor) -> NSRect {
        var frame = descriptor.frame
        let previewWindow = (CommandLine.arguments.contains("--preview-window") || CommandLine.arguments.contains("--live-preview-window")) && !isLocked
        if previewWindow {
            let width = min(1100,frame.width * 0.8), size = NSSize(width:width,height:width * 9 / 16)
            frame = NSRect(x:frame.midX-size.width/2,y:frame.midY-size.height/2,width:size.width,height:size.height)
        }
        return frame
    }
    private func rebuild(force: Bool = false) {
        let topology = topologyProvider()
        if !force, lastTopology == topology { apply(); return }
        reconcilingDisplays = true
        defer { reconcilingDisplays = false }
        let wanted = Set(topology.renderDisplays.map(\.id))
        var retained = [String:Surface]()
        for surface in surfaces {
            if !force && wanted.contains(surface.displayID) { retained[surface.displayID] = surface }
            else { retire(surface) }
        }
        if force && usesLockIntegration { lockSpace.reset() }
        var next: [Surface] = []
        for descriptor in topology.renderDisplays {
            guard let screen = screenProvider(descriptor.id) else { continue }
            if var surface = retained.removeValue(forKey:descriptor.id) {
                surface.screen = screen; surface.descriptor = descriptor
                let frame = canvasFrame(for:descriptor)
                if surface.panel.frame != frame { surface.panel.setFrame(frame,display:false) }
                let envelope = LockControlsGeometry.frame(in:descriptor.frame,safeAreaTop:descriptor.safeAreaTop,collapsed:false,lyricMode:true)
                if surface.controlsPanel.frame != envelope { surface.controlsPanel.setFrame(envelope,display:false) }
                surface.renderer.setDisplayScale(descriptor.scale); surface.light.setDisplayScale(descriptor.scale)
                surface.renderer.setRenderingScreen(screen);surface.light.setRenderingScreen(screen);surface.controls.setRenderingScreen(screen)
                next.append(surface)
            } else { next.append(makeSurface(screen:screen,descriptor:descriptor)) }
        }
        retained.values.forEach(retire)
        surfaces = next; lastTopology = topology
        topologyChanged?(topology)
        apply()
    }
    private func makeSurface(screen: NSScreen, descriptor: DisplayDescriptor) -> Surface {
            createdSurfaceCount += 1
            let livePreview = CommandLine.arguments.contains("--live-preview-window")
            let previewWindow = (CommandLine.arguments.contains("--preview-window") || livePreview) && !isLocked
            let frame = canvasFrame(for:descriptor)
            let mask: NSWindow.StyleMask = previewWindow ? [.titled, .miniaturizable] : [.borderless, .nonactivatingPanel]
            let panel = NSPanel(contentRect: frame, styleMask: mask, backing: .buffered, defer: false, screen: screen)
            panel.setFrame(frame,display:false)
            panel.title = previewWindow ? (livePreview ? "Mac Beats Live Preview" : "Mac Beats Preview") : "Mac Beats Lyrics"
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = !previewWindow
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.level = previewWindow ? .normal : NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1)
            panel.canBecomeVisibleWithoutLogin = true
            let renderer = LyricRendererView(frame: NSRect(origin: .zero, size: frame.size))
            renderer.setDisplayScale(descriptor.scale);renderer.setRenderingScreen(screen)
            renderer.autoresizingMask = [.width, .height]
            let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
            let lyricContainer = NSView(frame: container.bounds)
            lyricContainer.wantsLayer = true; lyricContainer.layer?.masksToBounds = true
            lyricContainer.autoresizingMask = [.width, .height]
            lyricContainer.addSubview(renderer)
            let backdrop = ListeningBackdropView(frame: container.bounds)
            backdrop.isHidden = true
            backdrop.autoresizingMask = [.width, .height]
            let lyricModeView = MacBeatsLyricModeView(frame: container.bounds)
            lyricModeView.autoresizingMask = [.width, .height]
            lyricModeView.presentationChanged = { [weak self] in self?.apply() }
            let light = AmbientLightView(frame: container.bounds)
            light.setDisplayScale(descriptor.scale);light.setRenderingScreen(screen)
            light.autoresizingMask = [.width, .height]
            let controls = MacBeatsLockControlsView(control: { [weak self] action in
                guard let self else {return}
                if !self.isLocked,self.displayLyricModes[descriptor.id] != nil {self.displayControl?(descriptor.id,action)}
                else {self.control?(action)}
            })
            controls.isHidden = true
            controls.autoresizingMask = [.width, .height]
            let controlsFrame = LockControlsGeometry.frame(in:descriptor.frame,safeAreaTop:descriptor.safeAreaTop,collapsed:false,lyricMode:true)
            let controlsPanel = MacBeatsControlsPanel(contentRect: controlsFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false, screen: screen)
            controlsPanel.setFrame(controlsFrame,display:false)
            controlsPanel.title = "Mac Beats · Music & Style"
            controlsPanel.backgroundColor = .clear; controlsPanel.isOpaque = false; controlsPanel.hasShadow = false
            controlsPanel.hidesOnDeactivate = false; controlsPanel.isReleasedWhenClosed = false
            controlsPanel.collectionBehavior = panel.collectionBehavior; controlsPanel.level = NSWindow.Level(rawValue: panel.level.rawValue + 1)
            let controlsHost = MacBeatsControlsHostingView(controls:controls,frame:NSRect(origin:.zero,size:controlsFrame.size))
            controls.setRenderingScreen(screen)
            controlsPanel.canBecomeVisibleWithoutLogin = true; controlsPanel.contentView = controlsHost
            container.addSubview(backdrop)
            container.addSubview(lyricModeView)
            container.addSubview(light)
            container.addSubview(lyricContainer)
            lyricModeView.installClockForeground(in: container, above: lyricContainer)
            let modeTransition = LockModeSurfaceTransition(lyrics: lyricContainer, renderer: renderer, mode: lyricModeView, host: container, controlsPanel: controlsPanel, controlsHost: controlsHost, ordinaryBackdrop: backdrop, light: light, automaticClock: automaticallyAnimates)
            modeTransition.settled = { [weak self] in self?.apply() }
            panel.contentView = container
            var lockAttached = true
            if isLocked && usesLockIntegration {
                let canvasAttached = lockSpace.attach(panel), controlsAttached = lockSpace.attach(controlsPanel)
                lockAttached = canvasAttached && controlsAttached
                if !lockAttached { lockSpace.detach(panel); lockSpace.detach(controlsPanel) }
            }
            return Surface(panel: panel, renderer: renderer, lyricContainer: lyricContainer, backdrop: backdrop, lyricModeView: lyricModeView, modeTransition: modeTransition, light: light,
                controls: controls, controlsHost: controlsHost, controlsPanel: controlsPanel, screen: screen, descriptor:descriptor,displayID:descriptor.id,lockSpaceAttached:lockAttached)
    }
    func update(_ state: LyricRenderState?, visible: Bool, preview: Bool, disabled: Set<String>, ambient: AmbientRenderState? = nil, ambientVisible: Bool = false, player: LumnDashboardModel? = nil, styleSwitcher: String? = nil, lockControls: LockControlsPresentation? = nil, darkBackdrop: Bool = false, lyricMode: Bool = false, lyricRegion: NSRect? = nil, displayRouting: DisplayRouting? = nil, playbackActive: Bool = true, displayLyricModes: [String:DisplayLyricModeSurface] = [:], ambientByDisplay: [String: AmbientRenderState] = [:]) {
        let started = ProcessInfo.processInfo.systemUptime
        updateCount += 1
        defer { maximumUpdateMilliseconds = max(maximumUpdateMilliseconds,(ProcessInfo.processInfo.systemUptime-started)*1000) }
        self.displayLyricModes = displayLyricModes
        self.playbackActive = playbackActive
        self.state = state
        self.visible = visible
        self.preview = preview
        self.disabled = disabled
        self.ambient = ambient
        self.ambientByDisplay = ambientByDisplay
        self.ambientVisible = ambientVisible
        self.player = player
        self.styleSwitcher = styleSwitcher
        self.darkBackdrop = darkBackdrop
        self.lockControls = lockControls
        self.lyricMode = lyricMode
        self.lyricRegion = lyricRegion
        self.displayRouting = displayRouting
        apply()
    }
    private func resolvedRoutes() -> (desktop:Set<String>,lockScreen:Set<String>,lights:Set<String>) {
        let topology = lastTopology ?? topologyProvider()
        let routing = displayRouting ?? DisplayRouting(desktop:.init(excludedIDs:disabled),lockScreen:.init(excludedIDs:disabled),lights:.init(excludedIDs:disabled))
        return (topology.resolve(routing.desktop).ids,topology.resolve(routing.lockScreen).ids,topology.resolve(routing.lights).ids)
    }
    private func apply() {
        let transitionTime = animationClock()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let routes = resolvedRoutes()
        for surface in surfaces {
            let lockReady = !isLocked || surface.lockSpaceAttached
            let immersive = isLocked ? nil : displayLyricModes[surface.displayID]
            let surfaceState = immersive?.state ?? (immersive == nil ? state : nil)
            let surfaceAmbient = immersive?.ambient ?? (immersive == nil ? ambientByDisplay[surface.displayID] ?? ambient : nil)
            let lyricAllowed = lockReady && (immersive != nil || (isLocked ? routes.lockScreen : routes.desktop).contains(surface.displayID))
            let lockAllowed = lockReady && routes.lockScreen.contains(surface.displayID)
            let showLyrics = (immersive?.lyricsVisible ?? visible) && surfaceState != nil && lyricAllowed
            let showLights = lockReady && (immersive?.lightsVisible ?? ambientVisible) && surfaceAmbient != nil && (immersive != nil || routes.lights.contains(surface.displayID))
            let selectedMode = immersive != nil || (isLocked && lyricMode && lockAllowed)
            let modeActive = selectedMode && playbackActive
            let fullBounds = surface.panel.contentView?.bounds ?? NSRect(origin: .zero, size: surface.panel.frame.size)
            let ordinaryRegion = LockLyricLayout.region(in: fullBounds, normalized: immersive == nil ? lyricRegion : nil, lyricMode: false)
            var controls = immersive?.controls ?? lockControls
            // Older call sites still receive one unified surface while the app
            // migrates to the explicit themed presentation.
            if controls == nil, player != nil || styleSwitcher != nil {
                let theme = LockControlsTheme(style: styleSwitcher.flatMap(LyricVisualStyle.init(rawValue:)) ?? state?.style ?? .fisheyeVisual,
                    primary: state?.primary ?? .white, accent: state?.highlight ?? .systemPink, secondary: state?.secondary ?? .systemPink)
                controls = LockControlsPresentation(model: player, theme: theme, collapsed: player == nil, showsStylePicker: styleSwitcher != nil)
            }
            // Keep Return/Resume reachable while the selected scene is visually
            // suppressed by pause. Its saved mode and player preference do not change.
            if var value = controls {
                // Adapt visibility on a value copy so writing mode, provenance,
                // and future presentation fields survive the real lock path.
                value.collapseForcedByInactivePlayback = !playbackActive
                value.collapsed = value.collapsed || !playbackActive
                value.lyricMode = selectedMode
                controls = value
            }
            let controlsVisible=((isLocked && lockAllowed) || immersive != nil) && controls != nil
            let ordinaryControlsFrame=controls.map {LockControlsGeometry.frame(in:surface.descriptor.frame,safeAreaTop:surface.descriptor.safeAreaTop,collapsed:$0.collapsed,hidden:$0.hidden,lyricMode:false)}
            let immersiveControlsFrame=controls.map {LockControlsGeometry.frame(in:surface.descriptor.frame,safeAreaTop:surface.descriptor.safeAreaTop,collapsed:$0.collapsed,hidden:$0.hidden,lyricMode:true)}
            if controlsVisible,let controls {
                // These are separate WindowServer surfaces. A layer zPosition
                // cannot raise controls above the canvas window (or its art).
                // Keep their relative level explicit in ordinary lock and mode.
                let controlsLevel = NSWindow.Level(rawValue: surface.panel.level.rawValue + 1)
                if surface.controlsPanel.level != controlsLevel {surface.controlsPanel.level=controlsLevel}
                surface.controls.update(controls,animated:false,externallyAnimated:true)
                surface.controls.isHidden=false
            } else {
                surface.controls.suspendAnimations();surface.controls.isHidden=true
                if surface.controlsPanel.isVisible {surface.controlsPanel.orderOut(nil)}
            }
            let incomingArtwork = controls?.model?.artwork ?? player?.artwork
            if modeActive {
                retainedModeArtwork[surface.displayID] = incomingArtwork
                retainedModeControls[surface.displayID] = controls
            } else if surface.modeTransition.progress == 0 {
                retainedModeArtwork.removeValue(forKey:surface.displayID)
                retainedModeControls.removeValue(forKey:surface.displayID)
            }
            // A missing/stale browser snapshot must not erase the album canvas
            // halfway through its composition fade. Fresh active tracks still
            // replace their artwork immediately, including an absent image.
            let modeArtwork = modeActive ? incomingArtwork : retainedModeArtwork[surface.displayID]
            let modeControls = controls ?? retainedModeControls[surface.displayID]
            surface.lyricModeView.update(active: modeActive, theme: modeControls?.theme,
                artwork: modeArtwork, displayScale: surface.descriptor.scale,
                presentation: modeControls?.lyricModePresentation ?? .init(), animated: false, externallyDriven: true)
            // Resolve obstacles after the real clock has its final presentation.
            // Store local targets through pause/exit fades, rather than shrinking
            // the outgoing cue when playback temporarily collapses its player.
            if surface.lyricContainer.frame != fullBounds {surface.lyricContainer.frame=fullBounds}
            if surface.renderer.frame != surface.lyricContainer.bounds {surface.renderer.frame=surface.lyricContainer.bounds}
            surface.lyricModeView.layoutSubtreeIfNeeded()
            let localPlayer=controlsVisible ? immersiveControlsFrame?.offsetBy(dx:-surface.panel.frame.minX,dy:-surface.panel.frame.minY):nil
            let horizontalGutter:CGFloat=(surfaceState?.style ?? modeControls?.theme.style) == .ribbon ? 56:12
            let candidate=ImmersiveSceneLayout.lyricViewport(in:fullBounds,clockFrame:surface.lyricModeView.targetClockFrame,playerFrame:localPlayer,horizontalGutter:horizontalGutter)
            if modeActive || (retainedImmersiveViewport[surface.displayID] != nil && retainedViewportCanvas[surface.displayID] != fullBounds.size) {
                retainedImmersiveViewport[surface.displayID]=candidate
                retainedViewportCanvas[surface.displayID]=fullBounds.size
            }
            let fullLyricFrame=retainedImmersiveViewport[surface.displayID] ?? candidate
            let preferredFocusRegion = immersive?.preferredLyricRegion ?? (immersive == nil ? lyricRegion : nil)
            let preferredFocusFrame = LockLyricLayout.region(in:fullBounds,normalized:preferredFocusRegion,lyricMode:false)
            surface.modeTransition.prepare(active:modeActive,ordinaryFrame:ordinaryRegion,fullFrame:fullLyricFrame,preferredFocusFrame:preferredFocusFrame,
                lyricsVisible:showLyrics,displayScale:surface.descriptor.scale,
                animated:surface.panel.isVisible || surface.controlsPanel.isVisible || allowsUnpresentedAnimations || immersive != nil,
                lightsVisible:showLights,cueIndex:surfaceState?.hasActiveCue == true ? surfaceState?.activeIndex:nil,words:surfaceState?.words,
                animatesViewportChanges:true,at:transitionTime)
            if controlsVisible,let controls,let ordinaryControlsFrame,let immersiveControlsFrame {
                surface.modeTransition.configureControls(ordinary:ordinaryControlsFrame,immersive:immersiveControlsFrame,
                    collapsed:controls.collapsed,hidden:controls.hidden,modeSelected:selectedMode,at:transitionTime)
                surface.controls.presentationTargetFrame=selectedMode ? immersiveControlsFrame:ordinaryControlsFrame
            }
            if !selectedMode && surface.modeTransition.progress==0 {
                retainedImmersiveViewport.removeValue(forKey:surface.displayID)
                retainedViewportCanvas.removeValue(forKey:surface.displayID)
            }
            let show = showLyrics || showLights || modeActive || surface.modeTransition.running
            let containedPreview = !isLocked && (CommandLine.arguments.contains("--preview-window") || CommandLine.arguments.contains("--live-preview-window"))
            surface.panel.backgroundColor = containedPreview ? NSColor(white: 0.02, alpha: 1) : .clear
            if showLyrics {
                if darkBackdrop && immersive == nil { retainedBackdrop.insert(surface.displayID) }
                else { retainedBackdrop.remove(surface.displayID) }
            }
            surface.backdrop.isHidden = !lyricAllowed || !retainedBackdrop.contains(surface.displayID)
            if surface.lyricContainer.frame != fullBounds { surface.lyricContainer.frame = fullBounds }
            let rendererFrame = surface.lyricContainer.bounds
            if surface.renderer.frame != rendererFrame { surface.renderer.frame = rendererFrame }
            surface.renderer.setDisplayScale(surface.descriptor.scale)
            let canvasWasVisible = surface.panel.isVisible
            if show {
                if presentsWindows && !surface.panel.isVisible { surface.panel.orderFrontRegardless() }
                let presentsLyrics = surface.modeTransition.lyricsPresenting
                surface.renderer.isHidden = !presentsLyrics
                surface.renderer.setRenderingEnabled(presentsLyrics)
                if showLyrics, var state = surfaceState {
                    state.typographyReferenceSize = (isLocked || immersive != nil) ? fullBounds.size : .zero
                    state.expandedContext = surface.modeTransition.progress >= 0.5
                    if modeActive, controls?.lyricModePresentation.wallpaper == .whitePaint {
                        state.lightBackground = true
                        state.primary = NSColor(white: 0.09, alpha: 1)
                        state.highlight = NSColor(srgbRed: 0.43, green: 0.12, blue: 0.18, alpha: 1)
                        state.secondary = NSColor(white: 0.23, alpha: 1)
                    }
                    retainedLyrics[surface.displayID] = state
                    surface.renderer.update(state)
                } else if presentsLyrics, retainedLyrics[surface.displayID]?.playing == true {
                    // The120Hz display clock can be ahead of the30Hz packet.
                    // Freeze its exact presented endpoint, including an empty gap.
                    let last = surface.renderer.frozenPresentedState
                    retainedLyrics[surface.displayID] = last
                    surface.renderer.update(last)
                    surface.modeTransition.retainPresentedCue(last.hasActiveCue ? last.activeIndex : nil)
                }
                if !presentsLyrics {
                    retainedLyrics.removeValue(forKey:surface.displayID)
                    retainedBackdrop.remove(surface.displayID)
                }
                // The final Metal drawable remains composited while opacity falls;
                // its audio/procedural clock stops immediately, avoiding a new zero-
                // energy frame that would make the rim disappear before its fade.
                surface.light.isHidden = !surface.modeTransition.lightsPresenting
                surface.light.setRenderingEnabled(showLights)
                if showLights, var ambient = surfaceAmbient {
                    if ambient.notchDepth > 0 {
                        ambient.notchDepth = surface.descriptor.safeAreaTop
                        ambient.notchWidth = surface.descriptor.notchWidth
                    }
                    surface.light.update(ambient)
                }
            } else {
                surface.renderer.isHidden = true
                surface.renderer.setRenderingEnabled(false)
                retainedLyrics.removeValue(forKey:surface.displayID)
                retainedBackdrop.remove(surface.displayID)
                surface.light.setRenderingEnabled(false)
                surface.light.isHidden = true
                if surface.panel.isVisible { surface.panel.orderOut(nil) }
            }
            surface.modeTransition.present(at: transitionTime)
            // Secure integration owns separate app Spaces. Present the canvas
            // first, then the controls, as well as retaining their window-level
            // relationship; never raise system authentication or lock Spaces.
            if presentsWindows && controlsVisible && (!surface.controlsPanel.isVisible || !canvasWasVisible && surface.panel.isVisible) {
                surface.controlsPanel.orderFrontRegardless()
            }
        }
    }
    /// Drives the exact production path in non-presenting native fixtures.
    func sampleTransitions(at time:TimeInterval) { surfaces.forEach { $0.modeTransition.sample(at:time) } }
    func hide() {
        displayLyricModes = [:]
        visible = false; ambientVisible = false; player = nil; styleSwitcher = nil; lockControls = nil; lyricMode = false
        surfaces.forEach { $0.modeTransition.stop() }
        apply()
    }
}

@MainActor
final class ListeningBackdropView: NSView {
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        // Dim the lyric field while leaving the real lock clock and login area clear.
        let colors = [0.0, 0, 0.97, 0.97, 0, 0].map { NSColor.black.withAlphaComponent($0) }
        let locations: [CGFloat] = [0, 0.11, 0.25, 0.64, 0.76, 1]
        NSGradient(colors: colors, atLocations: locations, colorSpace: .deviceRGB)?.draw(in: bounds, angle: 90)
    }
}
