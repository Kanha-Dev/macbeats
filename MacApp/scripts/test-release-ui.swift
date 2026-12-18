import AppKit

@main struct ReleaseUITests {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let suite = "MacBeats.ReleaseUI.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/release-ui")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var checks = 0, chromeRequests = 0, audioRequests = 0, completions = 0
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            precondition(condition(), message); checks += 1
        }
        func allViews(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(allViews) }
        func save(_ image: CGImage, _ name: String) throws {
            let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
            try png.write(to: output.appendingPathComponent(name))
        }
        func saveNative(_ view: NSView, _ name: String, scale: CGFloat) throws {
            view.layoutSubtreeIfNeeded()
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = view.bounds.size
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
        }
        func rgba(_ color: NSColor) -> [CGFloat] {
            let c = color.usingColorSpace(.sRGB)!
            return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent]
        }
        func over(_ foreground: NSColor, _ background: NSColor) -> NSColor {
            let f = rgba(foreground), b = rgba(background)
            return NSColor(srgbRed: f[0] * f[3] + b[0] * (1-f[3]), green: f[1] * f[3] + b[1] * (1-f[3]), blue: f[2] * f[3] + b[2] * (1-f[3]), alpha: 1)
        }
        func contrast(_ foreground: NSColor, _ background: NSColor) -> Double {
            func luminance(_ color: NSColor) -> Double {
                let c = rgba(color)
                func linear(_ value: CGFloat) -> Double { let x = Double(value); return x <= 0.04045 ? x / 12.92 : pow((x+0.055)/1.055, 2.4) }
                return linear(c[0]) * 0.2126 + linear(c[1]) * 0.7152 + linear(c[2]) * 0.0722
            }
            let a = luminance(over(foreground, background)), b = luminance(background)
            return (max(a,b)+0.05)/(min(a,b)+0.05)
        }
        func labelBackground(_ view: NSView, root: NSView, base: NSColor) -> NSColor {
            var chain: [NSView] = [], parent: NSView? = view.superview
            while let current = parent { chain.append(current); if current === root { break }; parent = current.superview }
            var background = base
            for current in chain.reversed() {
                if let cgColor = current.layer?.backgroundColor, let color = NSColor(cgColor: cgColor) { background = over(color, background) }
            }
            return background
        }
        var audioStatus: MacBeatsAudioSetupStatus = .unknown
        let setup = MacBeatsOnboardingController(settings: settings, enableAudio: { audioRequests += 1 },
            openChromeExtensions: { chromeRequests += 1 }, finish: { completions += 1 }, audioStatus: { audioStatus })
        for index in 0..<6 {
            guard let image = setup.renderSnapshot(stepIndex: index), let content = setup.window?.contentView else { fatalError("Setup step unavailable") }
            try save(image, "setup-\(index + 1).png")
            let views = allViews(content)
            let buttons = views.compactMap { $0 as? NSButton }
            expect(buttons.contains { $0.title == "Back" }, "Every setup step has Back")
            expect(buttons.contains { $0.title == (index == 5 ? "Open Mac Beats" : index == 0 ? "Get started" : "Continue") }, "Setup has one primary action")
            expect(chromeRequests == 0 && audioRequests == 0, "Opening setup never requests access")
            let visibleLabels = views.compactMap { $0 as? NSTextField }.filter { !$0.isHidden && !$0.stringValue.isEmpty }
            for label in visibleLabels {
                let rect = label.convert(label.bounds, to: content)
                expect(rect.minX >= -1 && rect.maxX <= content.bounds.maxX + 1 && rect.minY >= -1 && rect.maxY <= content.bounds.maxY + 1,
                       "Setup label inside window: \(label.stringValue)")
            }
            if index == 1 {
                buttons.first { $0.title == "Set up Chrome…" }!.performClick(nil)
                expect(chromeRequests == 1 && audioRequests == 0, "Only Chrome action prepares bridge")
                chromeRequests = 0
            }
            if index == 2 {
                buttons.first { $0.title == "Enable beat sync…" }!.performClick(nil)
                expect(audioRequests == 1, "Audio request needs its own explicit button")
                audioRequests = 0
            }
            if index == 3 {
                expect(!views.contains { $0 is NSPopUpButton }, "Setup appearance uses visible cards instead of native popups")
                let groups = views.compactMap { $0 as? MacBeatsNativeChoiceGroup }
                expect(groups.count == 2 && groups.allSatisfy { $0.choiceIDs.count == LyricVisualStyle.allCases.count }, "Both screens expose every current lyric style")
                let originalDesktop = settings.style, originalLock = settings.lockStyle
                for locked in [false, true] {
                    let prefix = locked ? "setup-lock-style:" : "setup-desktop-style:"
                    guard let group = groups.first(where: { $0.identifier?.rawValue == (locked ? "lockStyle" : "desktopStyle") }) else { fatalError("Setup style gallery unavailable") }
                    for style in LyricVisualStyle.allCases {
                        guard let choice = allViews(group).compactMap({ $0 as? NSButton }).first(where: { $0.identifier?.rawValue == "native-choice-" + prefix + style.rawValue }) else { fatalError("Native setup style card missing") }
                        expect(choice.accessibilityPerformPress(), "Every native setup style card accepts its accessible action")
                        expect((locked ? settings.lockStyle : settings.style) == style && group.selectedChoiceID == prefix + style.rawValue, "Visible setup choices update their own screen and selected indicator")
                    }
                    let original = locked ? originalLock : originalDesktop
                    allViews(group).compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "native-choice-" + prefix + original.rawValue }!.performClick(nil)
                }
                expect(settings.style == originalDesktop && settings.lockStyle == originalLock, "Setup style selections are independently reversible")
                expect(chromeRequests == 0 && audioRequests == 0 && completions == 0, "Appearance choices never request permissions or finish setup")
                if let image = setup.renderSnapshot(stepIndex: index) { try save(image, "setup-visible-style-cards-2x.png") }
                try saveNative(content, "setup-visible-style-cards-1x.png", scale: 1)
            }
        }
        var appearanceChecks: [[String: Any]] = []
        var retainedCardColors: [String: [CGFloat]] = [:]
        settings.appTheme = .original
        for mode in [BeatsOriginalAppearance.light, .dark, .light] {
            settings.originalAppearance = mode
            var minimumContrast = Double.greatestFiniteMagnitude, labelCount = 0
            for index in 0..<6 {
                guard setup.renderSnapshot(stepIndex: index) != nil, let window = setup.window, let content = window.contentView else { fatalError("Native appearance setup unavailable") }
                expect(window.appearance?.name == (mode == .light ? .aqua : .darkAqua), "Setup immediately applies the selected native appearance")
                window.effectiveAppearance.performAsCurrentDrawingAppearance {
                    for label in allViews(content).compactMap({ $0 as? NSTextField }).filter({ !$0.isHiddenOrHasHiddenAncestor && !$0.stringValue.isEmpty }) {
                        let background = labelBackground(label, root: content, base: settings.appTheme.palette.sidebar)
                        let measured = contrast(label.textColor ?? .labelColor, background)
                        minimumContrast = min(minimumContrast, measured); labelCount += 1
                        expect(measured >= 4.5, "Native \(mode.rawValue) setup label must be readable: \(label.stringValue), contrast \(measured)")
                    }
                }
                if index == 0 { try saveNative(content, "setup-original-\(mode.rawValue.lowercased())-welcome-2x.png", scale: 2) }
                if index == 3 {
                    try saveNative(content, "setup-original-\(mode.rawValue.lowercased())-styles-2x.png", scale: 2)
                    guard let choice = allViews(content).compactMap({ $0 as? NSButton }).first(where: { $0.identifier?.rawValue.hasPrefix("native-choice-setup-desktop-style:") == true && $0.state == .off && !$0.visibleRect.isEmpty }) else { fatalError("Visible native style choice unavailable") }
                    let rep = choice.bitmapImageRepForCachingDisplay(in: choice.bounds)!
                    choice.cacheDisplay(in: choice.bounds, to: rep)
                    var readableInk = 0
                    let scale = CGFloat(rep.pixelsWide) / choice.bounds.width
                    for y in Int(max(0, choice.bounds.midY-15)*scale)..<Int(min(choice.bounds.height, choice.bounds.midY+15)*scale) {
                        for x in Int(34*scale)..<Int(max(35,choice.bounds.width-26)*scale) {
                            if let pixel = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                                let level = (pixel.redComponent+pixel.greenComponent+pixel.blueComponent)/3
                                if mode == .light ? level < 0.45 : level > 0.65 { readableInk += 1 }
                            }
                        }
                    }
                    expect(readableInk > 20, "Style choice text visibly follows native \(mode.rawValue) appearance")
                    expect(choice.window === window, "Style choices stay attached to the setup window")
                }
            }
            appearanceChecks.append(["appearance":mode.rawValue,"labels":labelCount,"minimumCompositedLabelContrast":minimumContrast])
        }
        // Keep the same status card while changing the window appearance, proving
        // layer CGColors refresh instead of retaining their original RGB values.
        _ = setup.renderSnapshot(stepIndex: 0)
        let retainedContent = setup.window!.contentView!
        let retainedCard = allViews(retainedContent).first { $0.layer?.cornerRadius == 14 && $0.layer?.backgroundColor != nil }!
        var retainedSequence: [[CGFloat]] = []
        for appearance in [NSAppearance.Name.aqua, .darkAqua, .aqua] {
            setup.window!.appearance = NSAppearance(named: appearance)
            retainedContent.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            retainedCardColors[appearance.rawValue] = rgba(NSColor(cgColor: retainedCard.layer!.backgroundColor!)!)
            retainedSequence.append(retainedCardColors[appearance.rawValue]!)
        }
        expect(abs(retainedCardColors[NSAppearance.Name.aqua.rawValue]![0]-retainedCardColors[NSAppearance.Name.darkAqua.rawValue]![0]) > 0.5, "Retained setup card CGColors respond to light/dark reversals")
        expect(zip(retainedSequence[0], retainedSequence[2]).allSatisfy { abs($0-$1) < 0.01 }, "Retained card returns to its original Aqua colors")
        settings.originalAppearance = .system
        _ = setup.renderSnapshot(stepIndex: 0)
        expect(setup.window!.appearance == nil, "System setup appearance inherits macOS")
        var illustratedAppearanceChecks: [[String: Any]] = []
        for theme in MacBeatsAppTheme.allCases where theme != .original {
            settings.appTheme = theme
            // Naruto now has the requested burnt-orange/black reading surfaces.
            let expected: NSAppearance.Name = theme == .visual ? .aqua : .darkAqua
            var minimumContrast = Double.greatestFiniteMagnitude, labelCount = 0, files: [String] = []
            for stepIndex in 0..<6 {
                _ = setup.renderSnapshot(stepIndex: stepIndex)
                expect(setup.window!.appearance?.name == expected, "\(theme.rawValue) setup uses its requested light/dark appearance")
                expect(setup.window!.backgroundColor == theme.palette.sidebar, "Setup background follows the saved \(theme.rawValue) palette")
                let content = setup.window!.contentView!
                setup.window!.effectiveAppearance.performAsCurrentDrawingAppearance {
                    for label in allViews(content).compactMap({ $0 as? NSTextField }).filter({ !$0.isHiddenOrHasHiddenAncestor && !$0.stringValue.isEmpty }) {
                        let background = labelBackground(label, root: content, base: theme.palette.sidebar)
                        let measured = contrast(label.textColor ?? .labelColor, background)
                        minimumContrast = min(minimumContrast, measured); labelCount += 1
                        expect(measured >= 4.5, "\(theme.rawValue) setup step\(stepIndex+1) label must be readable: \(label.stringValue), contrast \(measured)")
                    }
                }
                let file = "setup-\(theme.rawValue.lowercased().replacingOccurrences(of: " ", with: "-"))-step\(stepIndex+1)-2x.png"
                try saveNative(content, file, scale: 2); files.append(file)
            }
            expect(labelCount > 0, "Every illustrated setup exposes readable text")
            illustratedAppearanceChecks.append(["theme": theme.rawValue, "nativeAppearance": expected.rawValue,
                "minimumTextContrast": minimumContrast, "visibleLabels": labelCount, "setupSteps": 6, "files": files])
        }
        expect(chromeRequests == 0 && audioRequests == 0 && completions == 0, "Appearance review never requests permission or completes setup")
        settings.appTheme = .original; settings.originalAppearance = .system
        audioStatus = .ready
        _ = setup.renderSnapshot(stepIndex: 2)
        let readyButton = allViews(setup.window!.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "Beat sync ready" }
        expect(readyButton?.isEnabled == false, "Ready audio is shown as observed and does not request again")
        setup.window?.close()
        expect(completions == 0, "Closing setup must not finish it or reopen Studio")
        setup.dismissForBackground()
        expect(completions == 0 && !settings.onboardingComplete, "Background dismissal preserves unfinished setup")
        _ = setup.renderSnapshot(stepIndex: 5)
        let finish = allViews(setup.window!.contentView!).compactMap { $0 as? NSButton }.first { $0.title == "Open Mac Beats" }!
        finish.performClick(nil)
        expect(completions == 1, "Explicit Finish still opens Studio through the supplied callback")
        setup.window?.close()
        expect(completions == 1, "Closing an already finished setup does not complete it twice")
        let shell = MacBeatsWindowController(settings: settings, livePresentation: LiveLyricsPresentation(), control: { _ in },
            audioAccess: {}, setup: {}, connect: {}, retry: {}, importLyrics: {})
        let model = shell.model
        model.navigate(to: .settings)
        model.navigate(to: .browser)
        expect(model.route.ancestors.last?.page == .settings, "YouTube Music has Settings ancestry")
        model.goBack(); expect(model.page == .settings, "Back returns from browser to Settings")
        model.navigate(to: .lock); model.navigate(to: .lock, appearance: .typography)
        expect(model.route.title == "Text & motion", "Text menu has short label")
        model.goBack(); expect(model.page == .lock && model.appearanceSection == .overview, "Back restores lock overview")
        let scenes: [(String, BeatsPage, BeatsSettingsSection)] = [
            ("settings", .settings, .overview), ("setup", .settings, .setup), ("about", .settings, .about),
            ("browser", .browser, .overview), ("lights", .lighting, .overview), ("desktop", .desktop, .overview), ("lock", .lock, .overview)]
        for (name, page, section) in scenes {
            model.navigate(to: page, settings: section)
            RunLoop.main.run(until: Date().addingTimeInterval(0.12))
            guard let content = shell.window?.contentView else { fatalError("Shell unavailable") }
            content.layoutSubtreeIfNeeded()
            if let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                content.cacheDisplay(in: content.bounds, to: rep)
                if let image = rep.cgImage { try save(image, "app-\(name).png") }
            }
        }
        let report: [String: Any] = ["passed": true, "checks": checks, "setupSteps": 6, "shellPages": scenes.count,"visibleSetupStyleActions":34,"nativeSetupPopups":0,
            "nativeSetupAppearances":appearanceChecks,"illustratedSetupAppearances":illustratedAppearanceChecks,"retainedSetupCardColors":retainedCardColors,
            "permissionsRequestedOnOpen": false, "separateExplicitAudioAction": true, "chromeConsentAutomated": false,
            "scope": "Isolated actual native app/controller, setup action dispatch and raster bounds. No Chrome, authentication or OS permission interaction."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("verification.json"))
        print("PASS \(checks) release UI/setup checks; five setup and\(scenes.count) shell snapshots")
    }
}
