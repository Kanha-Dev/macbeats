import AppKit
import SwiftUI
import CryptoKit

@MainActor private final class ThemeWorkbenchWindow: NSWindow {
    var available = true
    override var isVisible: Bool { available }
    override var occlusionState: NSWindow.OcclusionState { [] }
}

/// Final art must be reviewed behind the actual working interface, including
/// current lyrics and the complete theme gallery—not only a three-card sampler.
@main @MainActor enum ThemeWorkbenchTests {
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let filter = ProcessInfo.processInfo.environment["MACBEATS_THEME_FILTER"]
        let themes = MacBeatsAppTheme.allCases.filter { filter == nil || $0.rawValue.caseInsensitiveCompare(filter!) == .orderedSame || slug($0.rawValue) == slug(filter!) }
        precondition(!themes.isEmpty, "A filter must name an existing theme")
        let appearanceOverride = ProcessInfo.processInfo.environment["MACBEATS_THEME_NATIVE_APPEARANCE"]
        if let appearanceOverride {
            precondition(themes == [.original] && ["light", "dark"].contains(appearanceOverride), "Explicit inherited appearance is for the Original theme only")
            NSApp.appearance = NSAppearance(named: appearanceOverride == "light" ? .aqua : .darkAqua)
        }
        defer { NSApp.appearance = nil }
        let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/theme-workbench-1.23")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var textureEvidence: [String: Any] = [:]
#if MACBEATS_CHARCOAL_THEME_122
        if themes.contains(.haikyuu) {
            guard let url = BeatsThemeSurfaceAssets.charcoalURL, let image = BeatsThemeSurfaceAssets.charcoalImage else {
                preconditionFailure("Actual Haikyuu studio captures require the charcoal paint resource")
            }
            let data = try Data(contentsOf: url)
            precondition(url.lastPathComponent == "CharcoalPaint.png" && !data.isEmpty)
            precondition(image.width > 0 && image.height > 0 && max(image.width, image.height) <= 2048)
            textureEvidence = ["resourceURL": url.path, "resourceSHA256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                "resourceBytes": data.count, "decodedPixels": [image.width, image.height]]
        }
#endif
        let suite = "MacBeats.ThemeWorkbench.\(UUID())", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let sampleMotion = ProcessInfo.processInfo.environment["MACBEATS_THEME_SAMPLE_MOTION"] != "0"
        settings.style = .simple; settings.appThemeMotionEnabled = sampleMotion
        let comparisonPass = Int(ProcessInfo.processInfo.environment["MACBEATS_THEME_SELECTED_PASS"] ?? "0")!
        precondition((0...20).contains(comparisonPass))
        let sizes: [(Int, Int, Int)] = ProcessInfo.processInfo.environment["MACBEATS_THEME_WORKBENCH_SIZES"].map { value in
            value.split(separator: ",").map { item in
                let parts = item.split(separator: "@"), dimensions = parts[0].split(separator: "x")
                precondition(parts.count == 2 && dimensions.count == 2, "Use WIDTHxHEIGHT@SCALE for workbench sizes")
                let width = Int(dimensions[0])!, height = Int(dimensions[1])!, scale = Int(parts[1])!
                precondition(width >= 980 && height >= 700 && (1...2).contains(scale))
                return (width, height, scale)
            }
        } ?? [(1120, 790, 2), (980, 700, 2), (1728, 1117, 1)]
        precondition(!sizes.isEmpty)
        var commands = 0
        let source = LiveLyricsPresentation()
        let words = ["Every", "small", "detail", "光", "を", "見つけて", "Feel", "every", "word"].enumerated().map { RenderedWord(text: $0.element, lineID: $0.offset / 3) }
        func refresh() {
            source.update(.init(trackID: "theme-workbench-fixture", words: words,
                timing: words.enumerated().map { LyricWord(text: $0.element.text, start: Double($0.offset) * 100, end: Double($0.offset + 1) * 100) },
                position: 450, sampledAt: ProcessInfo.processInfo.systemUptime, playing: false, energy: 0, bass: 0, beat: 0), ambient: nil)
        }
        refresh()
#if MACBEATS_ART_DIRECTION_122
        let controller = MacBeatsWindowController(settings: settings, livePresentation: source,
            control: { _ in commands += 1 }, audioAccess: { commands += 1 }, setup: {}, connect: {}, retry: {}, importLyrics: {}, themeArtPass: comparisonPass)
#else
        let controller = MacBeatsWindowController(settings: settings, livePresentation: source,
            control: { _ in commands += 1 }, audioAccess: { commands += 1 }, setup: {}, connect: {}, retry: {}, importLyrics: {})
#endif
        let window = ThemeWorkbenchWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1120, height: 790), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = controller.window!.contentView
        defer { window.available = false; window.contentView = nil; window.close(); controller.window?.close() }
        let host = window.contentView!
        let art = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(starting: NSColor(srgbRed: 0.96, green: 0.52, blue: 0.12, alpha: 1), ending: NSColor(srgbRed: 0.22, green: 0.42, blue: 0.85, alpha: 1))!.draw(in: rect, angle: 35)
            ("MAC\nBEATS" as NSString).draw(in: rect.insetBy(dx: 30, dy: 60), withAttributes: [.font: NSFont.systemFont(ofSize: 26, weight: .black), .foregroundColor: NSColor.white])
            return true
        }
        controller.update(.init(title: "A little more alive · 光を見つけて", artist: "Mac Beats · Original fixture",
            artwork: art, position: 86, duration: 215, paused: true, lyricLine: "Feel every word", isConnected: true,
            sourceLabel: "Exact word by word sync · Native fixture", trackIdentifier: "theme-workbench-fixture"))
        let rapidSwitches = rapidThemeSwitchEvidence(controller, host: host, themes: themes,
            revision: comparisonPass == 0 ? 5 : (comparisonPass + 3) / 4)
        var rows: [[String: Any]] = []
        var standardGeometry: [String: [CGFloat]] = [:]
        var canvasSamples: [String: [(window: CGSize, canvas: CGRect)]] = [:]
        for theme in themes {
            controller.model.binding(\.appTheme).wrappedValue = theme
            for (page, section, name) in [(BeatsPage.listen, BeatsSettingsSection.overview, "now-playing"), (.settings, .appAppearance, "theme-gallery"), (.settings, .overview, "settings")] {
                controller.model.navigate(to: page, settings: section)
                for (width, height, scale) in sizes {
                    window.setContentSize(NSSize(width: width, height: height)); refresh(); settle(host)
                    precondition(host.fittingSize.width <= CGFloat(width) + 1, "Workbench must fit its window width")
                    let nativeAppearance = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])!
                    if theme == .original, let appearanceOverride {
                        precondition(nativeAppearance == (appearanceOverride == "light" ? .aqua : .darkAqua), "Original must inherit the explicit native appearance")
                    }
                    if theme != .original {
#if MACBEATS_ART_DIRECTION_122
                        precondition(nativeAppearance == (theme.prefersLightInterface ? .aqua : .darkAqua), "Native labels and controls must follow the theme's intended appearance")
#else
                        precondition(nativeAppearance == .darkAqua)
#endif
                    }
                    let motions = descendants(host).compactMap { $0 as? BeatsThemeMotionView }
                    precondition(motions.count == 1 && motions.allSatisfy { !$0.animationRunning }, "One disabled/sampled background motion layer, no thumbnail clocks")
                    if sampleMotion {
                        for motion in motions {
                            motion.render(at: 1.7, revision: comparisonPass == 0 ? 5 : (comparisonPass+3)/4)
                        }
                        host.displayIfNeeded()
                    }
                    let navigation = boundary("workspace-navigation-boundary", in: host)
                    let navigationFrame = topLeftFrame(navigation, in: host)
                    let navigationKind = verifyNavigation(frame: navigationFrame, in: host)
                    verifySameGeometry([navigationFrame.minX, navigationFrame.minY, navigationFrame.width, navigationFrame.height],
                        key: "navigation-\(width)x\(height)", references: &standardGeometry)
                    var evidence: [String: Any] = ["workspaceLayout": "standard",
                        "navigationKind": navigationKind, "navigationBoundary": rect(navigationFrame),
                        "geometryReferenceTheme": themes[0].rawValue,
                        "hostIsFlipped": host.isFlipped]
                    let sidebarAnchors = actionFrames(in: host).filter {
                        $0.minX >= navigationFrame.minX - 1 && $0.maxX <= navigationFrame.maxX + 1
                            && $0.width < navigationFrame.width - 1
                    }
                    precondition(sidebarAnchors.count >= 8 && sidebarAnchors.allSatisfy {
                        $0.minY >= navigationFrame.minY - 1 && $0.maxY <= navigationFrame.maxY + 1
                    }, "Every theme keeps its six sidebar routes, theme and Setup controls inside the window")
                    evidence["navigationActionAnchors"] = sidebarAnchors.map(rect)
                    if page == .listen {
                        let previews = descendants(host).compactMap { $0 as? BeatsLyricsPreviewView }
                        precondition(previews.count == 1 && previews[0].rendering)
                        let frame = topLeftFrame(previews[0], in: host)
                        precondition(frame.width > 500 && frame.height >= 200 && frame.minX >= -1 && frame.maxX <= host.bounds.width + 1,
                            "The single lyric renderer must retain useful horizontal space")
                        let transport = topLeftFrame(boundary("now-playing-transport-boundary", in: host), in: host)
                        let progress = descendants(host).compactMap { $0 as? BeatsSongProgressView }
                        precondition(progress.count == 1, "Every workspace has exactly one real song-progress control")
                        let progressFrame = topLeftFrame(progress[0], in: host)
                        precondition(progress[0].elapsed.stringValue == "1:26" && progress[0].duration.stringValue == "3:35"
                            && !progress[0].animationRunning, "Paused fixture retains its real progress labels without a running clock")
                        precondition(progressFrame.width >= 150 && transport.insetBy(dx: -1, dy: -1).contains(progressFrame),
                            "Progress stays inside the standard player")
                        let placement = verifyPlayerScene(navigation: navigationFrame, scene: frame,
                            transport: transport, in: host)
                        verifySameGeometry([transport.minX, transport.width, frame.minX, frame.width],
                            key: "listening-lanes-\(width)x\(height)", references: &standardGeometry)
                        let shortcutIdentifiers = ["Desktop", "Lock screen", "Lighting"].map { "now-playing-shortcut-\($0)" }
                        let shortcuts = shortcutIdentifiers.map { topLeftFrame(boundary($0, in: host), in: host) }
                        precondition(shortcuts.allSatisfy {
                            $0.minX > navigationFrame.maxX && $0.minY > frame.maxY && $0.width >= 100
                        }, "The standard scene is followed by three measured production shortcut targets")
                        precondition(shortcuts.allSatisfy {
                            $0.minX >= transport.minX - 1 && $0.maxX <= transport.maxX + 1
                                && abs($0.minY - shortcuts[0].minY) < 1 && abs($0.height - shortcuts[0].height) < 1
                        }, "Desktop, Lock screen and Lighting remain in one row inside the listening lane")
                        let shortcutVisibility = shortcuts.map { visibleFraction($0, in: host) }
                        if height >= 1000 {
                            precondition(shortcutVisibility.allSatisfy { $0 > 0.999 },
                                "Tall windows retain fully visible shortcut targets below the growing scene")
                        }
                        canvasSamples[theme.rawValue, default: []].append((CGSize(width: CGFloat(width), height: CGFloat(height)), frame))
                        evidence["activeLyricsCanvas"] = rect(frame)
                        evidence["transportBoundary"] = rect(transport)
                        evidence["progressBoundary"] = rect(progressFrame)
                        evidence["playerSceneArrangement"] = placement
                        evidence["singleLyricRenderer"] = true
                        evidence["singleSongProgress"] = true
                        evidence["transportVisibleFraction"] = visibleFraction(transport, in: host)
                        evidence["progressVisibleFraction"] = visibleFraction(progressFrame, in: host)
                        evidence["shortcutTargets"] = shortcuts.map(rect)
                        evidence["shortcutIdentifiers"] = shortcutIdentifiers
                        evidence["shortcutVisibleFractions"] = shortcutVisibility
                    } else if section == .appAppearance {
                        let buttons = descendants(host).compactMap { $0 as? BeatsSelectionButton }.filter { $0.identifier?.rawValue.hasPrefix("app-theme-hit-") == true }
                        precondition(!buttons.isEmpty && buttons.allSatisfy { $0.bounds.width >= 148 && $0.bounds.height >= 32 }, "Native whole-card theme targets must stay useful")
                        evidence["materializedNativeThemeCards"] = buttons.count
                    }
                    let file = "\(slug(theme.rawValue))-\(name)-\(width)x\(height)-\(scale)x.png"
                    let hash = try snapshot(host, scale: scale, to: out.appendingPathComponent(file))
                    if sampleMotion && page == .listen && theme != .original {
                        let firstNavigation = try regionHash(out.appendingPathComponent(file), frame: navigationFrame, scale: scale)
                        for motion in motions { motion.render(at: 5.3, revision: comparisonPass == 0 ? 5 : (comparisonPass+3)/4) }
                        host.displayIfNeeded()
                        let phaseFile="\(slug(theme.rawValue))-now-playing-phase5.3-\(width)x\(height)-\(scale)x.png"
                        let phaseHash=try snapshot(host, scale: scale, to: out.appendingPathComponent(phaseFile))
                        let secondNavigation = try regionHash(out.appendingPathComponent(phaseFile), frame: navigationFrame, scale: scale)
                        precondition(hash != phaseHash, "The actual full-window motion must change between sampled phases")
                        precondition(firstNavigation == secondNavigation, "\(theme.rawValue): motion must never paint into the measured standard left sidebar")
                        evidence["motionCanvasIsolation"]=["phases":[1.7,5.3],"otherPhaseFile":phaseFile,
                            "otherPhaseSHA256":phaseHash,"navigationSHA256":firstNavigation,"navigationUnchanged":true,
                            "navigationBoundary":rect(navigationFrame),"safeInsetPoints":1]
                    }
                    rows.append(["theme": theme.rawValue, "route": name, "window": [width, height], "scale": scale, "nativeAppearance": nativeAppearance.rawValue, "file": file, "sha256": hash, "evidence": evidence])
                }
            }
        }
        let canvasGrowth = verifyCanvasGrowth(canvasSamples)
        // Loading/disconnected copy needs the same foreground roles as live
        // lyrics on the contrasting ink cards, rather than light-shell ink.
        for theme in themes where theme.sceneInk != nil {
            controller.model.binding(\.appTheme).wrappedValue = theme
            controller.model.navigate(to: .listen)
            source.update(.init(trackID: "empty-scene", words: [], timing: [], position: 0,
                sampledAt: ProcessInfo.processInfo.systemUptime, playing: false,
                energy: 0, bass: 0, beat: 0), ambient: nil)
            controller.update(.init(title: "Connect your music", artist: "Mac Beats", paused: true,
                isConnected: false, sourceLabel: "Waiting for a connected music app"))
            window.setContentSize(NSSize(width: 1120, height: 790)); settle(host)
            precondition(!source.hasLyrics && host.fittingSize.width <= 1121)
            let file = "\(slug(theme.rawValue))-empty-scene-1120x790-2x.png"
            let hash = try snapshot(host, scale: 2, to: out.appendingPathComponent(file))
            rows.append(["theme": theme.rawValue, "route": "empty-scene", "window": [1120,790],
                "scale": 2, "file": file, "sha256": hash, "evidence": ["hasLyrics": false]])
            controller.model.navigate(to: .styles); settle(host)
            let compactFile = "\(slug(theme.rawValue))-empty-styles-1120x790-2x.png"
            let compactHash = try snapshot(host, scale: 2, to: out.appendingPathComponent(compactFile))
            rows.append(["theme": theme.rawValue, "route": "empty-styles", "window": [1120,790],
                "scale": 2, "file": compactFile, "sha256": compactHash, "evidence": ["hasLyrics": false]])
        }
        precondition(commands == 0)
        window.available = false
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        let report: [String: Any] = ["passed": true, "themes": themes.map(\.rawValue), "comparisonPass": comparisonPass, "sampledMotion": sampleMotion, "nativeAppearanceOverride": appearanceOverride ?? "System", "captures": rows, "playbackOrPermissionCommands": commands, "paintTexture": textureEvidence,
            "rapidThemeSwitches":rapidSwitches,
            "canvasGrowth": canvasGrowth,
            "scope": "Actual standard production workspace for every theme with original paused mixed-script lyrics, theme gallery and settings at three sizes. Measured shared left-rail/listening-lane geometry, player-before-scene order, shortcut targets and visibility, growing lyric canvas and transient renderer/progress counts. Theme typography may vary vertical measurements. Isolated preferences; no installed app interaction, native click coverage, compositor FPS or acoustic timing claim."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("verification.json"))
        print("PASS native workbench: \(themes.count) themes × 3 routes × \(sizes.count) sizes; \(rows.count) actual captures")
    }
    static func descendants(_ root: NSView) -> [NSView] { root.subviews.flatMap { [$0] + descendants($0) } }
    static func settle(_ root: NSView) { root.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.38)); root.layoutSubtreeIfNeeded() }
    static func slug(_ text: String) -> String { text.lowercased().replacingOccurrences(of: " ", with: "-") }
    static func actionFrames(in host: NSView) -> [CGRect] {
        descendants(host).filter {
            String(describing: type(of: $0)).contains("BeatsActionAnchorView")
                && !$0.isHiddenOrHasHiddenAncestor && $0.bounds.width > 1 && $0.bounds.height > 1
        }.map { topLeftFrame($0, in: host) }
    }
    static func verifySameGeometry(_ actual: [CGFloat], key: String, references: inout [String: [CGFloat]]) {
        if let expected = references[key] {
            precondition(actual.count == expected.count && zip(actual, expected).allSatisfy { abs($0.0 - $0.1) < 1 },
                "Every theme uses the same standard geometry at this window size: \(key)")
        } else { references[key] = actual }
    }
    static func verifyCanvasGrowth(_ samples: [String: [(window: CGSize, canvas: CGRect)]]) -> [[String: Any]] {
        var rows: [[String: Any]] = []
        for theme in samples.keys.sorted() {
            for shorter in samples[theme]! {
                for taller in samples[theme]! where taller.window.height - shorter.window.height >= 200
                    && taller.window.width >= shorter.window.width {
                    precondition(taller.canvas.height > shorter.canvas.height,
                        "The standard lyric canvas grows with the available viewport: \(theme)")
                    rows.append(["theme": theme, "shorterWindow": [shorter.window.width, shorter.window.height],
                        "tallerWindow": [taller.window.width, taller.window.height],
                        "shorterCanvasHeight": shorter.canvas.height, "tallerCanvasHeight": taller.canvas.height])
                }
            }
        }
        return rows
    }
    static func boundary(_ identifier: String, in host: NSView) -> NSView {
        let matches = descendants(host).filter { $0.identifier?.rawValue == identifier
            && !$0.isHiddenOrHasHiddenAncestor && $0.bounds.width > 1 && $0.bounds.height > 1 }
        if matches.count != 1 {
            print("BOUNDARY DIAGNOSTIC",identifier,matches.map { ["frame":rect(topLeftFrame($0,in:host)),
                "visibleRect":rect($0.visibleRect),"alpha":Double($0.alphaValue)] as [String:Any] })
            fflush(stdout)
        }
        precondition(matches.count == 1, "One measured native boundary required: \(identifier), found\(matches.count)")
        return matches[0]
    }
    /// PNG rows are top-first; AppKit's host may have either coordinate orientation.
    static func topLeftFrame(_ view: NSView, in host: NSView) -> CGRect {
        let f = view.convert(view.bounds, to: host)
        return CGRect(x:f.minX-host.bounds.minX,
            y:host.isFlipped ? f.minY-host.bounds.minY : host.bounds.maxY-f.maxY,
            width:f.width,height:f.height)
    }
    static func rect(_ frame: CGRect) -> [Double] {
        [frame.minX,frame.minY,frame.width,frame.height].map(Double.init)
    }
    static func visibleFraction(_ frame: CGRect, in host: NSView) -> Double {
        let visible = frame.intersection(CGRect(origin:.zero,size:host.bounds.size))
        return visible.isNull ? 0 : Double(visible.width*visible.height/max(1,frame.width*frame.height))
    }
    static func verifyNavigation(frame: CGRect, in host: NSView) -> String {
        precondition([frame.minX,frame.minY,frame.width,frame.height].allSatisfy(\.isFinite)
            && frame.minX >= -1 && frame.minY >= -1 && frame.maxX <= host.bounds.width+1
            && frame.maxY <= host.bounds.height+1, "Navigation remains inside the actual window")
        precondition(abs(frame.minX)<1 && abs(frame.minY)<1 && abs(frame.width-236)<1
            && abs(frame.height-host.bounds.height)<1, "Every theme keeps the standard 236-point full-height left sidebar")
        return "left"
    }
    static func verifyPlayerScene(navigation: CGRect, scene: CGRect,
                                  transport: CGRect, in host: NSView) -> String {
        precondition(transport.width>=200 && transport.height>=100 && transport.minX >= -1
            && transport.maxX<=host.bounds.width+1, "Player stays horizontally inside its workspace")
        precondition(scene.minX>navigation.maxX && transport.minX>navigation.maxX,
            "Player and scene stay to the right of the standard sidebar")
        precondition(transport.maxY<scene.minY, "Every theme places its player above the scene")
        precondition(visibleFraction(transport, in: host) > 0.999,
            "The standard player remains fully visible before the lyric scene")
        return "player-first-stack"
    }
    static func rapidThemeSwitchEvidence(_ controller: MacBeatsWindowController, host:NSView,
                                        themes:[MacBeatsAppTheme], revision:Int) -> [[String:Any]] {
        controller.model.navigate(to:.listen); settle(host)
        var rows:[[String:Any]]=[]
        for theme in themes + Array(themes.reversed()) {
            controller.model.binding(\.appTheme).wrappedValue=theme
            for delay in [0.0,0.02,0.04] {
                if delay>0 {RunLoop.main.run(until:Date().addingTimeInterval(delay))}
                host.layoutSubtreeIfNeeded()
                let motions=descendants(host).compactMap{$0 as? BeatsThemeMotionView}
                let previews=descendants(host).compactMap{$0 as? BeatsLyricsPreviewView}
                let progress=descendants(host).compactMap{$0 as? BeatsSongProgressView}
                precondition(motions.count==1 && previews.count==1 && progress.count==1,
                    "Rapid theme changes keep one ambient layer, lyric renderer and song-progress control")
                _ = boundary("now-playing-transport-boundary", in: host)
                for motion in motions {motion.render(at:1.7,revision:revision)}
                rows.append(["theme":theme.rawValue,"delaySeconds":delay,"motionLayers":motions.count,
                    "lyricRenderers":previews.count,"songProgressControls":progress.count,"transportBoundaries":1])
            }
        }
        settle(host)
        return rows
    }
    static func regionHash(_ url:URL,frame:CGRect,scale:Int)throws->String {
        let bitmap=NSBitmapImageRep(data:try Data(contentsOf:url))!
        precondition(bitmap.bitsPerSample == 8 && bitmap.samplesPerPixel == 4 && !bitmap.isPlanar)
        let safe=frame.insetBy(dx:1,dy:1),s=CGFloat(scale),bytes=bitmap.bitmapData!
        let x0=max(0,Int((safe.minX*s).rounded(.up))),x1=min(bitmap.pixelsWide,Int((safe.maxX*s).rounded(.down)))
        let y0=max(0,Int((safe.minY*s).rounded(.up))),y1=min(bitmap.pixelsHigh,Int((safe.maxY*s).rounded(.down)))
        precondition(x0<x1 && y0<y1, "Measured navigation has a nonempty1pt-safe raster region")
        var pixels=Data()
        for y in y0..<y1 {pixels.append(bytes+y*bitmap.bytesPerRow+x0*4,count:(x1-x0)*4)}
        return SHA256.hash(data:pixels).map{String(format:"%02x",$0)}.joined()
    }
    static func snapshot(_ view: NSView, scale: Int, to url: URL) throws -> String {
        let bounds = view.bounds, b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width) * scale, pixelsHigh: Int(bounds.height) * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        b.size = bounds.size; view.cacheDisplay(in: bounds, to: b)
        let data = b.representation(using: .png, properties: [:])!; try data.write(to: url)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
