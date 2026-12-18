import AppKit
import CryptoKit
import ImageIO

private final class DisplayModeNoNetwork: URLProtocol {
    static var requests = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests += 1
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
    override func stopLoading() {}
}
@MainActor private final class DisplayModeClock { var now = 100.0 }

/// Production coordinator → profile → nonpresenting native overlay path. All
/// song/lyrics/files are local, music apps/audio/private lock integration off.
@main @MainActor enum DisplayLyricModeTests {
    private static var checks = 0
    private static func check(_ value: @autoclosure () -> Bool, _ message: String) {
        checks += 1
        precondition(value(), message)
    }
    private static func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0]+descendants($0) } }
    private static func hash(_ value: String) -> String { SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined() }
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/display-lyric-mode-tests")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!)
        let support = home.appendingPathComponent("Support")
        check(support.standardizedFileURL != ChromePlaybackReader.fileURL.deletingLastPathComponent().standardizedFileURL, "Fixture support must be isolated")
        try FileManager.default.createDirectory(at: support.appendingPathComponent("Overrides"), withIntermediateDirectories: true)
        let suite = "MacBeatsDisplayLyricMode.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let a = DisplayDescriptor(id: "uuid:mode-a", legacyID: "1", name: "Retina mode fixture", frame: .init(x: 0, y: 0, width: 960, height: 620), scale: 2, isPrimary: true, isBuiltIn: true, safeAreaTop: 32, notchWidth: 120)
        let b = DisplayDescriptor(id: "uuid:mode-b", legacyID: "2", name: "Left mode fixture", frame: .init(x: -800, y: -100, width: 800, height: 600), scale: 1.5)
        let c = DisplayDescriptor(id: "uuid:ordinary", legacyID: "3", name: "Ordinary fixture", frame: .init(x: 960, y: 100, width: 744, height: 700), scale: 1)
        let mirror = DisplayDescriptor(id: "uuid:mirror-a", legacyID: "4", name: "Mirrored fixture", frame: a.frame, scale: 2, mirrorSourceID: a.id)
        var topology = DisplayTopology(displays: [a,b,c,mirror])
        check(topology.renderDisplays.count == 3 && topology.canonicalID(mirror.id) == a.id, "Mirror aliases use one physical canvas")
        let localBounds = NSRect(origin: .zero, size: a.frame.size), bottomCenter = NSPoint(x: 0.5, y: 0.08), faceSize = NSSize(width: 460, height: 174)
        let unlockedClock = LockLyricLayout.clockFrame(in: localBounds, center: bottomCenter, size: faceSize, avoidAuthentication: false)
        let lockClock = LockLyricLayout.clockFrame(in: localBounds, center: bottomCenter, size: faceSize)
        check(LyricModePresentation().reservesAuthenticationArea && lockClock.minY > unlockedClock.minY && localBounds.contains(unlockedClock), "Unlocked clock may occupy bottom-center while default lock layout avoids sign-in")

        settings.lockStyle = .shinobi; settings.lockFontName = "System"; settings.lockFontScale = 1.15
        settings.lockAutoSync = false; settings.lyricModeWallpaper = .bluePaint; settings.lyricModeClockStyle = .digital
        settings.lyricModeClockPosition = .init(x: 0.3, y: 0.7)
        let lockAppearance = settings.appearance(forLocked: true)
        let cloneA = settings.displayLyricModeProfile(for: a), cloneB = settings.displayLyricModeProfile(for: b)
        check(settings.displayLyricModeProfiles.isEmpty, "Reading defaults must not create active profiles")
        check(cloneA.displayName == a.name && cloneB.displayName == b.name, "Default clones retain display names")
        check(cloneA.style == lockAppearance.style && cloneA.fontScale == lockAppearance.fontScale && cloneA.autoSync == lockAppearance.autoSync, "Default clone copies lock appearance")
        check(cloneA.wallpaper == .bluePaint && cloneA.clockStyle == .digital && cloneA.clockPosition == settings.lyricModeClockPosition, "Default clone copies wallpaper/clock")
        var profileA = cloneA, profileB = cloneB
        profileA.style = .spiderVerse; profileA.wallpaper = .redPaint; profileA.clockStyle = .minimal
        profileA.clockPosition = bottomCenter; profileA.showLights = false
        profileA.primary = .init(.white); profileA.highlight = .init(.systemRed); profileA.autoSync = false
        profileB.style = .blueLock; profileB.wallpaper = .bluePaint; profileB.clockStyle = .digital
        profileB.clockPosition = .init(x: 0.72, y: 0.3); profileB.fontScale = 1.3; profileB.autoSync = false
        profileB.highlight = .init(.systemGreen); profileB.showLights = true
        settings.setDisplayLyricModeProfile(profileA, for: a.id); settings.setDisplayLyricModeProfile(profileB, for: b.id)
        let storedA = settings.displayLyricModeProfiles[a.id]!, storedB = settings.displayLyricModeProfiles[b.id]!
        check(AppSettings(defaults: defaults).displayLyricModeProfiles == settings.displayLyricModeProfiles, "Independent profiles persist")
        let revision = settings.presentationRevision
        settings.setDisplayLyricModeProfile(storedA, for: a.id); settings.removeDisplayLyricModeProfile(for: "not-saved")
        check(settings.presentationRevision == revision, "Same sanitized profile/removing absent key stay quiet")
        check(settings.lockStyle == .shinobi && settings.lyricModeWallpaper == .bluePaint && settings.style != .spiderVerse, "Profiles never mutate ordinary desktop/lock appearance")
        var malformed = DisplayLyricModeProfile()
        malformed.clockX = .nan; malformed.clockY = 4; malformed.fontScale = -2; malformed.opacity = .infinity
        malformed.animationIntensity = 99; malformed.displayName = String(repeating: "a", count: 300)
        malformed.fontName = String(repeating: "f", count: 300); malformed.customImagePath = String(repeating: "p", count: 9000)
        malformed.customImageBookmark = Data(repeating: 1, count: 262_145); malformed.primary.red = -.infinity
        let sanitized = malformed.sanitized
        check(sanitized.clockX == 0.18 && sanitized.clockY == 1 && sanitized.fontScale == 0.4 && sanitized.opacity == 1 && sanitized.animationIntensity == 2, "Numeric profile bounds are sanitized")
        check(sanitized.displayName.count == 256 && sanitized.fontName.count == 256 && sanitized.customImagePath.count == 8192 && sanitized.customImageBookmark == nil && sanitized.primary.red == 1, "Profile payload/color bounds are sanitized")
        settings.setDisplayLyricModeProfile(malformed, for: "uuid:disconnected")
        check(settings.displayLyricModeProfiles["uuid:disconnected"] == sanitized, "Disconnected profile persists without assigning a display")
        settings.removeDisplayLyricModeProfile(for: "uuid:disconnected")
        let goodData = defaults.data(forKey: "displayLyricModeProfiles")!
        defaults.set(Data("broken".utf8), forKey: "displayLyricModeProfiles")
        check(settings.displayLyricModeProfiles.isEmpty, "Malformed profile store safely falls back")
        defaults.set(goodData, forKey: "displayLyricModeProfiles")
        check(settings.displayLyricModeProfiles[a.id] == storedA, "Restoring valid data invalidates stale cache")

        settings.keepLyricsVisible = true; settings.alwaysVisible = true; settings.lockLyricsEnabled = true
        settings.audioReactive = false; settings.ambientEnabled = true; settings.lockLightsEnabled = true; settings.keepAwake = false
        settings.style = .simple; settings.lockStyle = .ribbon
        settings.desktopDisplaySelection = .init(mode: .all)
        settings.lockDisplaySelection = .init(mode: .selected, selectedIDs: [a.id], fallbackToPrimary: false)
        settings.lightsDisplaySelection = .init(mode: .all)
        guard let nativeScreen = NSScreen.screens.first else { preconditionFailure("Native fixture needs one screen") }
        let clock = DisplayModeClock()
        let overlays = OverlayController(topologyProvider: { topology }, screenProvider: { _ in nativeScreen }, observeDisplays: false,
            presentsWindows: false, usesLockIntegration: false, animationClock: { clock.now }, automaticallyAnimates: false, allowsUnpresentedAnimations: true)
        let configuration = URLSessionConfiguration.ephemeral; configuration.protocolClasses = [DisplayModeNoNetwork.self]
        let session = URLSession(configuration: configuration); defer { session.invalidateAndCancel() }
        let provider = LyricsProvider(cacheDirectory: support.appendingPathComponent("Lyrics"), session: session)
        let coordinator = PlaybackCoordinator(settings: settings, overlays: overlays, supportDirectory: support, lyricsProvider: provider, enablesNativePlayers: false)
        defer { coordinator.stop(); topology = .init(displays: []); overlays.refreshDisplays() }
        let mediaID = "OwnDisplay1"
        let lyrics = LyricsParser.lrc("[00:05.00]<00:05.00>Shared <00:06.00>song<00:08.00>\n[00:10.00]<00:10.00>Independent <00:11.00>screens<00:13.00>", duration: 60, source: "Imported LRC")!
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(lyrics))
        try JSONSerialization.data(withJSONObject: ["version": 1, "lyrics": body]).write(to: support.appendingPathComponent("Overrides/"+hash("youtube:"+mediaID)+".json"))
        var sequence = 0
        func write(_ paused: Bool = false, position: Double = 5.2) throws {
            sequence += 1; let now = Date().timeIntervalSince1970, uptime = ProcessInfo.processInfo.systemUptime
            let value: [String: Any] = ["protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 777, "mediaId": mediaID,
                "title": "Own display fixture", "artist": "Mac Beats", "pageURL": "https://music.youtube.com/watch?v="+mediaID,
                "duration": 60, "position": position, "playbackRate": 1, "paused": paused, "buffering": false, "isAdvertisement": false,
                "observedAt": now, "receivedAt": now, "sampledAt": now, "receivedUptime": uptime, "sampleAgeAtReceipt": 0,
                "sequence": sequence, "event": "fixture", "connected": true, "documentID": "own-display-fixture"]
            try JSONSerialization.data(withJSONObject: value).write(to: support.appendingPathComponent("playback.json"), options: .atomic)
        }
        func pump(_ seconds: Double = 0.15) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func settle() { clock.now += 2; overlays.sampleTransitions(at: clock.now) }
        func reports() -> [String: [String: Any]] { Dictionary(uniqueKeysWithValues: overlays.qualityDiagnostics.map { ($0["displayID"] as! String, $0) }) }
        func panel(_ id: String, controls: Bool = false) -> NSWindow {
            let key = controls ? "controlsWindowNumber" : "windowNumber", number = reports()[id]![key] as! Int
            return NSApp.windows.first { $0.windowNumber == number }!
        }
        func mode(_ id: String) -> MacBeatsLyricModeView { descendants(panel(id).contentView!).compactMap { $0 as? MacBeatsLyricModeView }.first! }
        func click(_ id: String, identifier: String) {
            let button = descendants(panel(id, controls: true).contentView!).compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == identifier }!
            check(button.isEnabled, "Actual native control is enabled: "+identifier); button.performClick(nil)
        }
        func clickLabel(_ id: String, label: String) {
            let button = descendants(panel(id, controls: true).contentView!).compactMap { $0 as? NSButton }.first { $0.accessibilityLabel() == label }!
            check(button.isEnabled, "Actual native control is enabled: "+label); button.performClick(nil)
        }
        var displayCallbacks: [[String: String]] = [], globalCallbacks: [String] = []
        let displayCallback = overlays.displayControl, globalCallback = overlays.control
        overlays.displayControl = { id, action in displayCallbacks.append(["id": id, "action": action]); displayCallback?(id, action) }
        overlays.control = { action in globalCallbacks.append(action); globalCallback?(action) }
        try write(); coordinator.start(); pump(0.65); settle()
        check(coordinator.livePresentation.hasLyrics && coordinator.sourceLookupCount == 1 && DisplayModeNoNetwork.requests == 0, "Local imported song loads without network (lyrics:\(coordinator.livePresentation.hasLyrics), lookups:\(coordinator.sourceLookupCount), network:\(DisplayModeNoNetwork.requests), status:\(coordinator.status))")
        let ordinaryPanel = panel(c.id), ordinaryRenderer = descendants(ordinaryPanel.contentView!).compactMap { $0 as? LyricRendererView }.first!
        let ordinaryStyle = reports()[c.id]!["style"] as! String
        coordinator.startDisplayLyricMode(on: "uuid:offline")
        check(coordinator.activeLyricModeDisplayIDs.isEmpty, "Disconnected request never falls back onto another screen")
        coordinator.startDisplayLyricMode(on: mirror.id); coordinator.startDisplayLyricMode(on: b.id); pump(); settle()
        check(coordinator.activeLyricModeDisplayIDs == [a.id,b.id], "Mirror request canonicalizes; two simultaneous sessions")
        let updates = overlays.updateCount, lookups = coordinator.sourceLookupCount
        coordinator.startDisplayLyricMode(on: mirror.id); coordinator.stopDisplayLyricMode(on: "uuid:offline")
        check(overlays.updateCount == updates && coordinator.sourceLookupCount == lookups, "Repeated start/absent stop perform no overlay work")
        var rows = reports()
        for descriptor in [a,b] {
            check(rows[descriptor.id]!["lyricMode"] as? Bool == true && rows[descriptor.id]!["unlockedLyricMode"] as? Bool == true, "Independent fullscreen scene is active")
            check(panel(descriptor.id).frame == descriptor.frame && !panel(descriptor.id).isVisible, "Native window uses own negative-origin frame without presentation")
            check(rows[descriptor.id]!["targetRasterWidth"] as? Int == Int(descriptor.frame.width*descriptor.scale), "Native renderer uses its own display scale")
            let f = rows[descriptor.id]!["lockControlsFrame"] as! [String: CGFloat]
            check(descriptor.frame.contains(.init(x: f["x"]!, y: f["y"]!, width: f["width"]!, height: f["height"]!)), "Controls fit their own global display")
        }
        check(rows[a.id]!["style"] as? String == storedA.style.rawValue && rows[b.id]!["style"] as? String == storedB.style.rawValue, "Per-display lyric styles reach native renderers")
        check(mode(a.id).resolvedClockStyle == storedA.clockStyle && mode(b.id).resolvedClockStyle == storedB.clockStyle && mode(a.id).clockFrame != mode(b.id).clockFrame, "Clock face/position are independent")
        mode(a.id).layoutSubtreeIfNeeded()
        check(mode(a.id).currentPresentation?.reservesAuthenticationArea == false && mode(a.id).clockFrame.minY < localBounds.height*0.24 && abs(mode(a.id).clockFrame.midX-localBounds.midX) < 1, "Actual unlocked native clock reaches bottom-center login region")
        check(rows[a.id]!["lightVisibilityOpacity"] as? Double == 0 && rows[b.id]!["lightVisibilityOpacity"] as? Double == 1, "Lights preference is per display")
        // Appearance shares the exact source anchor. Each display independently
        // samples it at its own callback instant, so presented time may differ
        // by one frame rather than being bit-for-bit identical packet time.
        let aRow = rows[a.id]!, bRow = rows[b.id]!
        let sharedAnchor = aRow["visualAnchorPosition"] as? Double
        let sharedRate = aRow["visualAnchorRate"] as? Double
        let sharedCueCount = aRow["visualCueCount"] as? Int
        check(sharedAnchor != nil && sharedAnchor == bRow["visualAnchorPosition"] as? Double &&
              sharedRate == 1 && sharedRate == bRow["visualAnchorRate"] as? Double &&
              sharedCueCount == lyrics.words.count && sharedCueCount == bRow["visualCueCount"] as? Int,
              "Appearance preserves the exact shared source anchor, rate and complete cue timeline")
        let aTime = aRow["presentedPlaybackTime"] as! Double, bTime = bRow["presentedPlaybackTime"] as! Double
        let aFPS = (aRow["frameClock"] as! [String: Any])["requestedFPS"] as! Int
        let bFPS = (bRow["frameClock"] as! [String: Any])["requestedFPS"] as! Int
        let frameTolerance = 1 / Double(min(aFPS, bFPS))
        let phaseDifference = abs(aTime-bTime)
        check(aTime.isFinite && bTime.isFinite && aTime >= sharedAnchor! && bTime >= sharedAnchor! &&
              phaseDifference <= frameTolerance,
              "Independent displayed samples agree within one frame (delta:\(phaseDifference), bound:\(frameTolerance), FPS:\(aFPS)/\(bFPS))")
        let sharedTimingVerification: [String: Any] = ["anchorPosition": sharedAnchor!, "rate": sharedRate!,
            "cueCount": sharedCueCount!, "aPresentedTime": aTime, "bPresentedTime": bTime,
            "aRequestedFPS": aFPS, "bRequestedFPS": bFPS, "phaseDifferenceSeconds": phaseDifference,
            "oneFrameBoundSeconds": frameTolerance, "exactSharedAnchor": true]
        check(rows[c.id]!["selectedLyricMode"] as? Bool == false && rows[c.id]!["style"] as? String == ordinaryStyle && panel(c.id) === ordinaryPanel, "Third ordinary display is unchanged")
        let bBefore = settings.displayLyricModeProfiles[b.id]!, lockBefore = settings.lockStyle, bLoads = mode(b.id).wallpaperLoadCount
        click(a.id, identifier: "cycleLockClockStyle"); pump()
        check(settings.displayLyricModeProfiles[a.id]!.clockStyle != storedA.clockStyle && settings.displayLyricModeProfiles[b.id] == bBefore && settings.lockStyle == lockBefore, "Native clock action edits only its display profile")
        check(displayCallbacks.last?["id"] == a.id && displayCallbacks.last?["action"] == "nextLockClockStyle" && globalCallbacks.isEmpty, "Native unlocked control carries physical display ID")
        let aStyle = settings.displayLyricModeProfiles[a.id]!.style
        clickLabel(a.id, label: "Next lyric style"); pump()
        check(settings.displayLyricModeProfiles[a.id]!.style != aStyle && settings.displayLyricModeProfiles[b.id] == bBefore && settings.lockStyle == lockBefore, "Native style action edits only its display profile")
        clickLabel(a.id, label: "Collapse player"); pump(); settle()
        check(settings.displayLyricModeProfiles[a.id]!.controlsCollapsed && !settings.displayLyricModeProfiles[b.id]!.controlsCollapsed, "Native collapse affects one display")
        clickLabel(a.id, label: "Expand player"); pump(); settle()
        clickLabel(a.id, label: "Hide lock-screen controls"); pump(); settle()
        check(settings.displayLyricModeProfiles[a.id]!.controlsHidden && !settings.displayLyricModeProfiles[b.id]!.controlsHidden, "Native hide affects one display")
        click(a.id, identifier: "restoreLockControls"); pump(); settle()
        check(!settings.displayLyricModeProfiles[a.id]!.controlsHidden, "Native restore remains reachable")
        var edit = settings.displayLyricModeProfiles[a.id]!
        edit.style = .alchemy; edit.wallpaper = .whitePaint
        let aLoads = mode(a.id).wallpaperLoadCount
        settings.setDisplayLyricModeProfile(edit, for: a.id); pump()
        check(reports()[a.id]!["style"] as? String == edit.style.rawValue && mode(a.id).wallpaperLoadCount == aLoads+1 && mode(b.id).wallpaperLoadCount == bLoads, "Style/wallpaper edits update one existing surface")
        check(settings.displayLyricModeProfiles[b.id] == bBefore && descendants(panel(c.id).contentView!).contains { $0 === ordinaryRenderer }, "Other profiles/native renderer identities survive edits")
        clickLabel(a.id, label: "Hide lock-screen controls"); pump(); settle()
        try write(true); pump(); let beforeFade = reports()[a.id]!["lyricVisibilityOpacity"] as! Double
        clock.now += 0.12; overlays.sampleTransitions(at: clock.now); rows = reports()
        let fade = rows[a.id]!["lyricVisibilityOpacity"] as! Double
        check(beforeFade == 1 && fade > 0 && fade < 1 && rows[a.id]!["selectedLyricMode"] as? Bool == true, "Pause preserves selected session and fades current lyrics")
        let frozenCue = rows[a.id]!["presentedCueIndex"] as! Int
        try write(true, position: 40); pump(); clock.now += 0.08; overlays.sampleTransitions(at: clock.now)
        check(reports()[a.id]!["presentedCueIndex"] as? Int == frozenCue, "Paused retiring cue never jumps to stale playback position")
        settle(); rows = reports()
        check([a.id,b.id].allSatisfy { rows[$0]!["lyricMode"] as? Bool == false && rows[$0]!["lyricVisibilityOpacity"] as? Double == 0 }, "Pause fully retires both fullscreen compositions")
        check(!mode(a.id).clockTickRunning && !mode(b.id).clockTickRunning, "Paused scenes retain no clock timers")
        check(!settings.displayLyricModeProfiles[a.id]!.controlsCollapsed && !settings.displayLyricModeProfiles[b.id]!.controlsCollapsed, "Pause collapse never mutates saved player preferences")
        panel(a.id, controls: true).contentView!.layoutSubtreeIfNeeded()
        let pausedExit = descendants(panel(a.id, controls: true).contentView!).compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == "toggleLockLyricMode" }!
        check(pausedExit.title == "Exit" && !pausedExit.isHiddenOrHasHiddenAncestor && pausedExit.isEnabled, "Paused scene keeps native Exit reachable")
        let pausedLatin = descendants(panel(a.id, controls: true).contentView!).first { $0.accessibilityIdentifier() == "toggleLyricTextMode" }!
        let common = panel(a.id, controls: true).contentView!
        let exitRect = pausedExit.convert(pausedExit.bounds, to: common), latinRect = pausedLatin.convert(pausedLatin.bounds, to: common)
        check(settings.displayLyricModeProfiles[a.id]!.controlsHidden && reports()[a.id]!["controlsModeProgress"] as? Double == 1, "Paused hidden scene retains selected-mode controls geometry")
        check(!pausedLatin.isHiddenOrHasHiddenAncestor && !exitRect.intersects(latinRect) && common.bounds.contains(exitRect) && common.bounds.contains(latinRect), "Paused hidden Exit/Latin controls are visible, disjoint and inside their host")
        let pausedCard = reports()[a.id]!["lockControlsFrame"] as! [String: CGFloat]
        check(abs(pausedCard["height"]!-LockControlsGeometry.lyricModeRestoreSize.height) < 0.1, "Paused hidden scene keeps80pt restore grid")
        try write(); pump(); settle()
        let outgoingA = mode(a.id).currentPresentation!, outgoingAClock = mode(a.id).resolvedClockStyle
        check(outgoingA.wallpaper == .whitePaint, "Outgoing A uses nondefault white paint")
        coordinator.stopDisplayLyricMode(on: a.id); pump()
        check(mode(a.id).currentPresentation == outgoingA && mode(a.id).resolvedClockStyle == outgoingAClock, "Exit retains outgoing wallpaper/clock at start")
        clock.now += 0.14; overlays.sampleTransitions(at: clock.now)
        check(mode(a.id).transitionBackgroundOpacity > 0 && mode(a.id).transitionBackgroundOpacity < 1 && mode(a.id).currentPresentation == outgoingA && mode(a.id).resolvedClockStyle == outgoingAClock, "White paint and clock remain through exit fade")
        settle(); rows = reports()
        check(rows[b.id]!["retainedModePresentations"] as? Int == 1, "Exit releases A outgoing presentation while B retains its active one")
        check(coordinator.activeLyricModeDisplayIDs == [b.id] && rows[a.id]!["selectedLyricMode"] as? Bool == false && rows[b.id]!["lyricMode"] as? Bool == true, "Stopping one session leaves the other active")
        coordinator.startDisplayLyricMode(on: a.id); pump(); settle()
        topology = .init(displays: [a,c,mirror]); overlays.refreshDisplays(); pump(); settle()
        check(reports()[b.id] == nil && coordinator.activeLyricModeDisplayIDs.contains(b.id) && reports()[c.id]!["selectedLyricMode"] as? Bool == false, "Unplugged session is suspended without fallback/reassignment")
        let repluggedB = DisplayDescriptor(id: b.id, legacyID: "202", name: b.name, frame: .init(x: -850, y: 50, width: 850, height: 650), scale: 2)
        topology = .init(displays: [a,repluggedB,c,mirror]); overlays.refreshDisplays(); pump(); settle(); rows = reports()
        check(rows[b.id]!["lyricMode"] as? Bool == true && rows[b.id]!["style"] as? String == storedB.style.rawValue && settings.displayLyricModeProfiles[b.id] == bBefore, "Replug stable UUID resumes its own profile despite changed numeric ID")
        check(panel(b.id).frame == repluggedB.frame && rows[b.id]!["backingScale"] as? Double == 2, "Replug updates geometry/scale")
        overlays.transition(toLocked: true); pump(); settle(); rows = reports()
        check(coordinator.activeLyricModeDisplayIDs == [a.id,b.id] && rows.values.allSatisfy { $0["unlockedLyricMode"] as? Bool == false }, "Lock suspends unlocked sessions without discarding selection")
        check(rows[a.id]!["style"] as? String == settings.lockStyle.rawValue && rows[b.id]!["lyricMode"] as? Bool == false, "Real lock scene uses ordinary lock profile/routing")
        check(mode(a.id).currentPresentation?.reservesAuthenticationArea == true, "Real lock presentation keeps authentication exclusion enabled")
        overlays.transition(toLocked: false); pump(); settle(); rows = reports()
        check([a.id,b.id].allSatisfy { rows[$0]!["lyricMode"] as? Bool == true } && rows[a.id]!["style"] as? String == edit.style.rawValue && rows[b.id]!["style"] as? String == storedB.style.rawValue, "Unlock restores independent active scenes")
        click(a.id, identifier: "toggleLockLyricMode"); pump(); settle()
        check(coordinator.activeLyricModeDisplayIDs == [b.id] && displayCallbacks.last?["id"] == a.id, "Native Exit stops only its own display")
        let outgoingB = mode(b.id).currentPresentation!, outgoingBClock = mode(b.id).resolvedClockStyle
        check(outgoingB.wallpaper == .bluePaint, "Outgoing B uses nondefault blue paint")
        coordinator.sendControl("stopAllDisplayLyricModes"); pump()
        clock.now += 0.14; overlays.sampleTransitions(at: clock.now)
        check(mode(b.id).transitionBackgroundOpacity > 0 && mode(b.id).transitionBackgroundOpacity < 1 && mode(b.id).currentPresentation == outgoingB && mode(b.id).resolvedClockStyle == outgoingBClock, "Blue paint and clock remain through stop-all fade")
        settle()
        check(coordinator.activeLyricModeDisplayIDs.isEmpty && reports().values.allSatisfy { $0["selectedLyricMode"] as? Bool == false }, "Stop all returns every display to ordinary presentation")
        check(reports().values.allSatisfy { $0["retainedModePresentations"] as? Int == 0 }, "Settled exits release every retained presentation")
        check(DisplayModeNoNetwork.requests == 0 && coordinator.sourceLookupCount == lookups, "All display appearance/lifecycle work reuses the same local lyric request")
        check(NSApp.windows.allSatisfy { !$0.isVisible }, "No fixture window was presented")
        let saved = settings.displayLyricModeProfiles
        coordinator.stop(); topology = .init(displays: []); overlays.refreshDisplays()
        check(overlays.qualityDiagnostics.isEmpty && overlays.retainedLyricStateCount == 0 && overlays.retainedModeArtworkCount == 0, "Final teardown releases all surfaces/cues/artwork")
        check(AppSettings(defaults: defaults).displayLyricModeProfiles == saved, "Teardown preserves saved profiles for later launch")
        let report: [String: Any] = ["passed": true, "checks": checks, "sharedTiming": sharedTimingVerification, "syntheticDisplays": 3, "mirrorCanonical": true, "negativeOriginsAndMixedDPI": true, "simultaneousSessions": 2, "nativeDisplayCallbacks": displayCallbacks, "globalCallbacks": globalCallbacks, "networkRequests": DisplayModeNoNetwork.requests, "sourceLookupCount": lookups, "windowsPresented": false, "audioOpened": false, "privateLockAPIUsed": false, "physicalSecondMonitorTested": false, "profileCountAfterStop": saved.count, "scope": "Actual production settings/coordinator/local imported lyrics/nonpresenting native overlays; synthetic topology. Real monitor hotplug, lock authentication, compositor FPS and system wallpaper remain unverified."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("verification.json"))
        print("PASS \(checks) independent display Lyric Mode checks; 2sessions/3synthetic displays, native callbacks, pause/replug/lock lifecycle; no presented windows, music-app/audio access or network")
    }
}
