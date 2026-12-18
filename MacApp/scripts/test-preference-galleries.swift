import AppKit
import SwiftUI

@main @MainActor enum PreferenceGalleryTests {
    static var checks = 0
    static func expect(_ value: @autoclosure () -> Bool, _ note: String) {
        precondition(value(), note); checks += 1
    }
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let baseline = CommandLine.arguments.contains("--baseline")
        let path = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("--") } ?? "build/preference-galleries"
        let out = URL(fileURLWithPath: path); try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let name = "MacBeats.PreferenceGallery.\(UUID())", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        if !baseline {
            for retired in ["Idle", "No Animation"] {
                defaults.set(retired, forKey: "ambientMode")
                expect(settings.ambientMode == .perimeter, "Retired light choices resolve to the current default")
                expect(defaults.string(forKey: "ambientMode") == retired, "Reading legacy settings does not rewrite user data")
            }
            defaults.removeObject(forKey: "ambientMode")
        }
        settings.appTheme = .spiderman; settings.style = .sunflower; settings.lockStyle = .visual
        settings.browserLyricsMode = "macBeats"; settings.browserLyricsStyle = .simple
        let live = LiveLyricsPresentation()
        let words = "Let these lights carry every word".split(separator: " ").enumerated().map { RenderedWord(text: String($0.element), lineID: $0.offset / 3) }
        func refresh() {
            live.update(.init(trackID: "preference-fixture", words: words,
                timing: words.enumerated().map { LyricWord(text: $0.element.text, start: Double($0.offset) * 100, end: Double($0.offset + 1) * 100) },
                position: 250, sampledAt: ProcessInfo.processInfo.systemUptime, playing: false, energy: 0, bass: 0, beat: 0), ambient: nil)
        }
        var requests = 0, nativeMouseChoices = 0, accessibleChoices = 0
        let controller = MacBeatsWindowController(settings: settings, livePresentation: live, control: { _ in requests += 1 }, audioAccess: { requests += 1 }, setup: { requests += 1 }, connect: { requests += 1 }, retry: { requests += 1 }, importLyrics: { requests += 1 })
        let window = controller.window!, host = window.contentView!
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000)); window.orderFront(nil)
        defer { window.close() }
        let routes: [(String, BeatsRoute)] = [
            ("lights", .init(page: .lighting, appearance: .overview, settings: .overview)),
            ("typeface", .init(page: .desktop, appearance: .typography, settings: .overview)),
            ("browser", .init(page: .browser, appearance: .overview, settings: .overview)),
            ("music-players", .init(page: .settings, appearance: .overview, settings: .musicApps)),
            ("displays", .init(page: .settings, appearance: .overview, settings: .displays))]
        for (file, route) in routes {
            controller.model.navigate(to: route.page, appearance: route.appearance, settings: route.settings)
            window.setContentSize(NSSize(width: 1120, height: 790)); refresh(); settle(host)
            try capture(host, out.appendingPathComponent(file + "-1120-2x.png"), scale: 2)
            if !baseline {
                window.setContentSize(NSSize(width: 980, height: 790)); refresh(); settle(host)
                try capture(host, out.appendingPathComponent(file + "-980-1x.png"), scale: 1)
            }
        }
        if !baseline {
            window.setContentSize(NSSize(width: 1120, height: 790))
            func navigate(_ page: BeatsPage, appearance: BeatsAppearanceSection = .overview, settings section: BeatsSettingsSection = .overview) {
                controller.model.navigate(to: page, appearance: appearance, settings: section); refresh(); settle(host)
            }
            func choose(_ identifier: String) -> NSButton {
                guard let button = locate(host, identifier: identifier) else { fatalError("Missing visible preference: \(identifier)") }
                expect(button.isEnabled && button.acceptsFirstResponder && button.acceptsFirstMouse(for: nil), "Preference retains native input/focus")
                expect(button.bounds.height >= 32, "Preference target is comfortably sized")
                expect(button.accessibilityLabel()?.isEmpty == false && button.toolTip?.isEmpty == false, "Choices expose names and help")
                if (nativeMouseChoices + accessibleChoices).isMultiple(of: 2) {
                    let point = button.convert(NSPoint(x: 6, y: button.bounds.midY), to: nil)
                    let down = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                    window.sendEvent(down); nativeMouseChoices += 1
                } else {
                    expect(button.accessibilityPerformPress(), "Accessible choice action is handled"); accessibleChoices += 1
                }
                refresh(); settle(host)
                expect(button.accessibilityValue() as? String == "Selected", "The current choice exposes its selected state")
                return button
            }
            for locked in [false, true] {
                navigate(locked ? .lock : .desktop, appearance: .typography)
                let otherFont = locked ? settings.fontName : settings.lockFontName
                for font in ["SF Pro", "SF Rounded", "New York", "Helvetica Neue", "Avenir Next", "Futura", "Didot"] {
                    _ = choose("typeface-choice-\(font)")
                    expect((locked ? settings.lockFontName : settings.fontName) == font, "Typeface selects the intended appearance")
                    expect((locked ? settings.fontName : settings.lockFontName) == otherFont, "Typeface selection leaves the other screen unchanged")
                }
            }
            expect(settings.fontName == "Didot" && settings.lockFontName == "Didot", "Desktop and lock bindings persist independently")
            navigate(.lighting)
            expect(!AmbientAnimationMode.allCases.map(\.rawValue).contains("Idle") && !AmbientAnimationMode.allCases.map(\.rawValue).contains("No Animation"), "Retired light styles stay out of cycling/pickers")
            expect(locate(host, identifier: "light-style-choice-Idle", requiresHit: false) == nil && locate(host, identifier: "light-style-choice-No Animation", requiresHit: false) == nil, "Retired light choices have no gallery card")
            for mode in AmbientAnimationMode.allCases {
                _ = choose("light-style-choice-\(mode.rawValue)"); expect(settings.ambientMode == mode, "Every light style is selectable")
            }
            let lightButton = locate(host, identifier: "light-style-choice-Default")!
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
            window.makeFirstResponder(lightButton); lightButton.keyDown(with: event); settle(host)
            expect(settings.ambientMode == .standard, "Focused cards handle Space")
            let revision = controller.model.revision
            lightButton.accessibilityPerformPress()
            expect(controller.model.revision == revision, "Selecting the current choice is a no-op")
            let anotherLight = locate(host, identifier: "light-style-choice-Music Sync")!
            anotherLight.accessibilityPerformPress(); lightButton.accessibilityPerformPress()
            expect(settings.ambientMode == .standard, "Rapid choices before redraw read the current binding")
            navigate(.browser)
            for style in LyricVisualStyle.allCases {
                _ = choose("browser-style-choice-\(style.rendererIndex)")
                expect(settings.browserLyricsStyle == style, "Each browser style is represented")
            }
            settings.browserLyricsMode = "default"; controller.model.revision += 1; settle(host)
            let disabled = locate(host, identifier: "browser-style-choice-\(LyricVisualStyle.simple.rendererIndex)", requiresHit: false)!
            let previous = settings.browserLyricsStyle
            expect(!disabled.isEnabled && !disabled.accessibilityPerformPress(), "YouTube default disables native style actions")
            disabled.keyDown(with: event)
            let disabledPoint = disabled.convert(NSPoint(x: 6, y: disabled.bounds.midY), to: nil)
            let disabledClick = NSEvent.mouseEvent(with: .leftMouseDown, location: disabledPoint, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 1)!
            window.sendEvent(disabledClick)
            expect(settings.browserLyricsStyle == previous, "Disabled keyboard input cannot change a style")
            try capture(host, out.appendingPathComponent("browser-default-disabled-2x.png"), scale: 2)
            settings.browserLyricsMode = "macBeats"; controller.model.revision += 1
            navigate(.settings, settings: .musicApps)
            for value in AppSettings.musicAppPreferenceValues {
                _ = choose("music-player-choice-\(value)"); expect(settings.musicAppPreference == value, "Player identity is stored, not its display label")
            }
            navigate(.settings, settings: .displays)
            let targets: [(String, ReferenceWritableKeyPath<AppSettings, DisplaySelection>)] = [
                ("Desktop lyrics", \.desktopDisplaySelection), ("Lock-screen lyrics", \.lockDisplaySelection), ("Screen lighting", \.lightsDisplaySelection)]
            for (title, path) in targets {
                settings[keyPath: path] = .init(mode: .selected, selectedIDs: ["fixture-screen"], excludedIDs: ["old-screen"], fallbackToPrimary: false)
                controller.model.revision += 1; settle(host)
                for mode in DisplayTargetMode.allCases {
                    _ = choose("display-choice-\(title)-\(mode.rawValue)")
                    let value = settings[keyPath: path]
                    expect(value.mode == mode, "Each display target switches through the visible gallery")
                    expect(value.selectedIDs == ["fixture-screen"] && value.excludedIDs == ["old-screen"] && !value.fallbackToPrimary,
                        "Switching display mode preserves IDs, exclusions and fallback")
                }
            }
            expect(requests == 0, "Preference browsing never controls playback or requests permission")
        }
        let report: [String: Any] = ["passed": true, "baseline": baseline, "checks": checks,
            "routes": routes.map(\.0), "permissionOrPlaybackActions": requests,
            "nativeMouseChoices": nativeMouseChoices, "accessibleChoices": accessibleChoices,
            "scope": baseline ? "Five native route captures from immutable prechange source; no input test claim." : "Actual native settings window, isolated preferences, source-backed galleries and1x/2x renders. Mouse/focus/Space/accessibility actions stay inside the fixture; no installed playback or permissions changed."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("verification.json"))
        print(baseline ? "PASS five baseline route captures; no input test claim" : "PASS \(checks) preference-gallery checks; native selectors, disabled input, independent bindings and1x/2x routes")
    }
    static func settle(_ view: NSView) { view.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.08)); view.layoutSubtreeIfNeeded() }
    static func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    static func locate(_ host: NSView, identifier: String, requiresHit: Bool = true) -> NSButton? {
        func visible() -> NSButton? {
            guard let button = descendants(host).compactMap({ $0 as? NSButton }).first(where: { $0.identifier?.rawValue == identifier }) else { return nil }
            let frame = button.convert(button.bounds, to: host)
            guard host.bounds.insetBy(dx: 0, dy: 4).contains(frame) else { return nil }
            if let clip = button.enclosingScrollView?.contentView, !clip.bounds.contains(button.convert(button.bounds, to: clip)) { return nil }
            if requiresHit {
                let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: host.superview)
                guard host.hitTest(point) === button else { return nil }
            }
            return button
        }
        if let button = visible() { return button }
        for _ in 0..<5 {
            if let button = descendants(host).compactMap({ $0 as? NSButton }).first(where: { $0.identifier?.rawValue == identifier }) { button.scrollToVisible(button.bounds); settle(host) }
            if let button = visible() { return button }
        }
        for scroll in descendants(host).compactMap({ $0 as? NSScrollView }) {
            let maximum = max(0, (scroll.documentView?.bounds.height ?? 0) - scroll.contentView.bounds.height)
            for step in 0...24 {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: maximum * Double(step) / 24)); scroll.reflectScrolledClipView(scroll.contentView); settle(host)
                if let button = visible() { return button }
            }
        }
        return nil
    }
    static func capture(_ view: NSView, _ url: URL, scale: CGFloat) throws {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = view.bounds.size; view.cacheDisplay(in: view.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }
}
