import AppKit
import CryptoKit

/// Runs the actual coordinator/timer/reader/override/overlay call path in a
/// temporary home, with nonpresented panels and private lock integration off.
@main enum LockPlaybackTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let fixtureHome = ProcessInfo.processInfo.environment["MAC_BEATS_FIXTURE_HOME"]!
        let support = URL(fileURLWithPath: fixtureHome).appendingPathComponent("Support")
        precondition(support.path != ChromePlaybackReader.fileURL.deletingLastPathComponent().path, "Refuse to touch production support files")
        try FileManager.default.createDirectory(at: support.appendingPathComponent("Overrides"), withIntermediateDirectories: true)
        let id = "OwnFixture1"
        let timed = LyricsParser.lrc("[00:05.00]<00:05.00>आगे <00:06.00>बढ़ो<00:08.00>\n[00:10.00]<00:10.00>चलते <00:11.00>रहना<00:13.00>", duration: 60, source: "Imported LRC")!
        let key = SHA256.hash(data: Data(("youtube:" + id).utf8)).map { String(format: "%02x", $0) }.joined()
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(timed))
        try JSONSerialization.data(withJSONObject: ["version": 1, "lyrics": body]).write(to: support.appendingPathComponent("Overrides/\(key).json"))
        let suite = "MacBeatsLockPlaybackFixture.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.keepLyricsVisible = true; settings.alwaysVisible = true; settings.lockLyricsEnabled = true
        settings.audioReactive = false; settings.ambientEnabled = false; settings.keepAwake = false
        settings.lockStyle = .simple; settings.style = .simple
        guard let screen = NSScreen.screens.first else { fatalError("An AppKit screen is required") }
        let descriptor = DisplayDescriptor(id: "uuid:fixture", legacyID: "1", name: "Own fixture", frame: NSRect(x: 0, y: 0, width: 960, height: 620), scale: 2, isPrimary: true)
        let overlays = OverlayController(topologyProvider: { .init(displays: [descriptor]) }, screenProvider: { _ in screen }, observeDisplays: false, presentsWindows: false, usesLockIntegration: false)
        let coordinator = PlaybackCoordinator(settings: settings, overlays: overlays, supportDirectory: support)
        var sequence = 0
        func write(paused: Bool = false, buffering: Bool = false, ad: Bool = false, connected: Bool = true, age: Double = 0) throws {
            sequence += 1
            let now = Date().timeIntervalSince1970 - age, uptime = ProcessInfo.processInfo.systemUptime - age
            let value: [String: Any] = ["protocolVersion": 1, "source": "youtube-music-chrome", "tabId": 42,
                "mediaId": id, "title": "Own fixture", "artist": "Mac Beats", "pageURL": "https://music.youtube.com/watch?v=" + id,
                "duration": 60, "position": 5.2, "playbackRate": 1, "paused": paused, "buffering": buffering, "isAdvertisement": ad,
                "observedAt": now, "receivedAt": now, "sampledAt": now, "receivedUptime": uptime, "sampleAgeAtReceipt": 0,
                "sequence": sequence, "event": "fixture", "connected": connected, "documentID": "own-fixture"]
            try JSONSerialization.data(withJSONObject: value).write(to: support.appendingPathComponent("playback.json"), options: .atomic)
        }
        func pump(_ seconds: Double = 0.16) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
        func renderers(in view: NSView) -> [LyricRendererView] {
            (view as? LyricRendererView).map { [$0] } ?? view.subviews.flatMap { renderers(in: $0) }
        }
        func renderer() -> LyricRendererView {
            let number = overlays.qualityDiagnostics[0]["windowNumber"] as! Int
            return NSApp.windows.first { $0.windowNumber == number }!.contentView.map { renderers(in: $0).first! }!
        }
        func findMode(in view: NSView) -> MacBeatsLyricModeView? {
            if let mode = view as? MacBeatsLyricModeView { return mode }
            return view.subviews.compactMap { findMode(in: $0) }.first
        }
        func hidden(_ label: String) {
            precondition(renderer().isHiddenOrHasHiddenAncestor, "Frozen lock lyrics leaked: " + label)
            let report = overlays.qualityDiagnostics[0]
            let capture = report["lyricModeTransition"] as! [String: Any]
            precondition(capture["captures"] as? Int == 0 && capture["outgoingOpacity"] as? Double == 0,
                         "Outgoing captured lyric leaked: " + label)
            print("PASS lock lyrics hidden: " + label)
        }
        func writingAvailable(_ label: String, mode: String = "romanized") {
            let report = overlays.qualityDiagnostics[0]["lockWritingControl"] as! [String: Any]
            precondition(report["mode"] as? String == mode, "Real overlay lost writing mode: " + label)
            precondition(report["availableInLayout"] as? Bool == true, "Writing switch is clipped/hidden: " + label)
            if mode == "romanized" {
                precondition(report["origin"] as? String == "local", "Real overlay lost reading origin: " + label)
                precondition((report["status"] as? String)?.contains("Locally converted") == true, "Real overlay lost reading status: " + label)
            }
            print("PASS real overlay writing control available: " + label)
        }
        try write(); coordinator.start(); defer { coordinator.stop() }
        pump(0.95)
        precondition(!renderer().isHiddenOrHasHiddenAncestor, "Actual imported timeline must load")
        precondition(coordinator.menuPlaybackAvailable && !coordinator.menuIsPaused)
        overlays.transition(toLocked: true); pump()
        precondition(!renderer().isHiddenOrHasHiddenAncestor, "Playing lyrics must show while locked")
        coordinator.sendControl("toggleLyricTextMode"); pump(0.4)
        writingAvailable("playing, expanded")
        coordinator.sendControl("toggleLockControlsCollapsed"); pump()
        writingAvailable("playing, compact")
        coordinator.sendControl("hideLockControls"); pump()
        writingAvailable("hidden restore toolbar")
        coordinator.sendControl("showLockControls"); pump()
        coordinator.sendControl("toggleLockControlsCollapsed"); pump()
        settings.lyricModeClockStyle = .automatic
        coordinator.sendControl("nextLockClockStyle")
        precondition(settings.lyricModeClockStyle == .automatic, "Ordinary lock screen must ignore Lyric Mode clock actions")
        try write(paused: true); pump(); hidden("paused despite keep-visible preference")
        writingAvailable("automatically compact while paused")
        precondition(coordinator.menuPlaybackAvailable && coordinator.menuIsPaused)
        try write(); pump(); precondition(!renderer().isHiddenOrHasHiddenAncestor, "Resume restores lyrics")
        coordinator.sendControl("toggleLockLyricMode"); pump(0.06)
        writingAvailable("Lyric Mode")
        let modeView = findMode(in: renderer().window!.contentView!)!
        let clockStyles = LyricModeClockStyle.allCases
        for index in 1...clockStyles.count {
            coordinator.sendControl("nextLockClockStyle")
            let expected = clockStyles[index % clockStyles.count]
            precondition(settings.lyricModeClockStyle == expected, "Clock action must cycle each style and wrap")
            pump(0.04)
            precondition(modeView.resolvedClockStyle == MacBeatsLyricModeView.clockStyle(expected, lyricStyle: settings.lockStyle.rawValue), "Saved clock choice must reach the live overlay")
        }
        precondition(!FileManager.default.fileExists(atPath: support.appendingPathComponent("playback-command.json").path), "Clock changes must not send music commands")
        try write(paused: true); pump(); hidden("pause during transition")
        writingAvailable("paused Lyric Mode")
        precondition(coordinator.lockLyricMode, "Paused controls retain explicit Lyric Mode and Return")
        coordinator.sendControl("nextLockClockStyle"); pump()
        precondition(settings.lyricModeClockStyle == .minimal, "Clock selection stays available when paused in Lyric Mode")
        precondition(AppSettings(defaults: defaults).lyricModeClockStyle == .minimal, "Clock preference must persist")
        try write(); pump(); precondition(!renderer().isHiddenOrHasHiddenAncestor, "Resume in Lyric Mode restores lyrics")
        try write(buffering: true); pump(); hidden("buffering")
        try write(ad: true); pump(); hidden("advertisement")
        precondition(!coordinator.menuPlaybackAvailable)
        try write(connected: false); pump(); hidden("disconnect")
        try write(age: 5); pump(); hidden("stale playing clock")
        precondition(!coordinator.menuPlaybackAvailable)
        try write(paused: true); pump(); coordinator.togglePreview(); pump(); hidden("explicit demo cannot bypass lock pause")
        overlays.transition(toLocked: false); coordinator.togglePreview(); pump()
        precondition(!renderer().isHiddenOrHasHiddenAncestor, "Paused desktop context remains available")
        precondition(!coordinator.lockLyricMode, "Unlock resets immersive mode")
        coordinator.sendControl("nextLockClockStyle")
        precondition(settings.lyricModeClockStyle == .minimal, "Unlocked app must ignore Lyric Mode clock actions")
        print("PASS real coordinator call path: imported cues, lock/play/pause/resume, transition pause, buffering/ad/disconnect/stale/demo guards, menu state, independent desktop retention and all17 persisted Lyric Mode clock choices; no windows shown, no audio opened")
    }
}
