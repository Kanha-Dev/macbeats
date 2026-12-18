import AppKit
import SwiftUI
import CryptoKit

private struct IllustratedThemeSampler: View {
    let theme: MacBeatsAppTheme
    var body: some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:21) {
                Label("Mac Beats",systemImage:theme.symbol).beatsFont(22,weight:.bold,heading:true).padding(.bottom,32)
                ForEach(["Now Playing","Styles","Desktop","Lock Screen","Settings"],id:\.self) { name in
                    Text(name).beatsFont(13,weight:name == "Settings" ? .semibold : .regular)
                        .padding(12).frame(maxWidth:.infinity,alignment:.leading)
                        .modifier(BeatsThemeNavigationModifier(theme:theme,selected:name == "Settings"))
                }
                Spacer()
                Text("Made by\ngithub:kanha-dev").beatsFont(11).foregroundStyle(Color(nsColor:theme.palette.muted))
            }.padding(23).frame(width:218).background(BeatsSidebarSurface(theme:theme))
            VStack(alignment:.leading,spacing:24) {
                Text(theme.design.name).beatsFont(34,weight:theme.design.headingWeight,heading:true)
                Text("An illustrated listening room, made for your music.").beatsFont(14).foregroundStyle(Color(nsColor:theme.palette.muted))
                VStack(alignment:.leading,spacing:14) {
                    Text("Make it yours").beatsFont(20,weight:.semibold,heading:true)
                    Text("Wallpaper, words and motion. Every setting has its own place.").beatsFont(13)
                    HStack {Button("Preview"){};Button("Customize"){};Spacer()}
                }.padding(24).frame(maxWidth:.infinity,alignment:.leading).modifier(BeatsThemeCardModifier())
                HStack(alignment:.top,spacing:16) {
                    VStack(alignment:.leading,spacing:13) { Text("Lyrics & sync").beatsFont(18,weight:.semibold,heading:true);Text("Exact words first. Estimates when needed.").beatsFont(13) }
                        .padding(22).frame(maxWidth:.infinity,minHeight:125,alignment:.topLeading).modifier(BeatsThemeCardModifier())
                    VStack(alignment:.leading,spacing:13) { Text("Your scene").beatsFont(18,weight:.semibold,heading:true);Text("An illustration behind every card.").beatsFont(13) }
                        .padding(22).frame(maxWidth:.infinity,minHeight:125,alignment:.topLeading).modifier(BeatsThemeCardModifier())
                }
                Spacer(minLength:24)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 16, alignment: .leading)], alignment: .leading, spacing: 10) {
                    ForEach(theme.illustrationFeatures, id: \.self) { feature in
                        Text(feature)
                            .beatsFont(11)
                            .foregroundStyle(Color(nsColor:theme.palette.muted))
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }.padding(35).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).background(BeatsThemeBackdrop(theme:theme))
        }.foregroundStyle(Color(nsColor:theme.palette.text)).environment(\.macBeatsTheme,theme)
            .buttonStyle(BeatsThemedButtonStyle(theme:theme))
    }
}

@main @MainActor enum ThemeIllustrationTests {
    static func main() throws {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.prohibited)
        let environment = ProcessInfo.processInfo.environment
        let filter = environment["MACBEATS_THEME_FILTER"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let themes = MacBeatsAppTheme.allCases.filter { filter == nil || filter!.isEmpty || $0.rawValue.caseInsensitiveCompare(filter!) == .orderedSame || slug($0.rawValue) == slug(filter!) }
        precondition(!themes.isEmpty, "MACBEATS_THEME_FILTER must name an existing theme")
        let reviewPasses = [4, 8, 12, 16, 20]
        let passes = environment["MACBEATS_THEME_PASSES"].map { $0.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) } } ?? reviewPasses
        precondition(!passes.isEmpty && Set(passes).count == passes.count && passes.allSatisfy { reviewPasses.contains($0) }, "Passes must be distinct cumulative review stages: 4, 8, 12, 16, 20")
        let selectedPassOverride = environment["MACBEATS_THEME_SELECTED_PASS"].map { Int($0)! }
        precondition(selectedPassOverride == nil || (1...20).contains(selectedPassOverride!))
        let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/theme-illustrations-1.23")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 1120, height: 790), styleMask: [.borderless], backing: .buffered, defer: false)
        defer { window.close(); NSApp.appearance = nil }
        var textureEvidence: [String: Any] = [:]
#if MACBEATS_CHARCOAL_THEME_122
        if themes.contains(.haikyuu) {
            guard let url = BeatsThemeSurfaceAssets.charcoalURL, let image = BeatsThemeSurfaceAssets.charcoalImage else {
                preconditionFailure("Haikyuu must load its actual bundled charcoal paint image")
            }
            let data = try Data(contentsOf: url)
            precondition(url.lastPathComponent == "CharcoalPaint.png" && !data.isEmpty)
            precondition(image.width > 0 && image.height > 0 && max(image.width, image.height) <= 2048)
            window.setContentSize(NSSize(width: 640, height: 360))
            let host = NSHostingView(rootView: BeatsCharcoalThemeTexture().frame(width: 640, height: 360))
            mount(host, in: window, size: NSSize(width: 640, height: 360))
            let file = "haikyuu-charcoal-production-texture-1x.png"
            let raster = try snapshot(host, scale: 1, to: out.appendingPathComponent(file))
            var tones = Set<Int>(), minimum = 1.0, maximum = 0.0
            for y in stride(from: 0, to: raster.pixelsHigh, by: 5) {
                for x in stride(from: 0, to: raster.pixelsWide, by: 5) {
                    let color = raster.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
                    precondition(color.alphaComponent > 0.95, "The production texture must paint real pixels")
                    let tone = Double(0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent)
                    minimum = min(minimum, tone); maximum = max(maximum, tone)
                    tones.insert(Int((tone * 65535).rounded()))
                }
            }
            precondition(tones.count > 64 && maximum - minimum > 0.02, "Charcoal paint must have spatial pigment detail, not a missing/flat background")
            textureEvidence = ["resourceURL": url.path, "resourceSHA256": SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                "resourceBytes": data.count, "decodedPixels": [image.width, image.height], "productionTextureView": file,
                "sampledDistinctLuminanceLevels": tones.count, "sampledLuminanceRange": [minimum, maximum], "rasterSHA256": digest(raster)]
        }
#endif
        var results: [[String: Any]] = [], finals: [(NSBitmapImageRep, String)] = []
        var nativeCaptures = 0, finalSizeChecks = 0
        var headingFaces = Set<String>(), bodyFaces = Set<String>()
        for theme in themes {
#if MACBEATS_ART_DIRECTION_122
            let selectedPass = selectedPassOverride ?? BeatsDetailedThemeArtwork.selectedPass(for: theme)
            var defaultEnvironment = EnvironmentValues()
            defaultEnvironment.macBeatsTheme = theme
            defaultEnvironment.beatsThemeArtPass = 0
            let effectiveProductionPass = defaultEnvironment.beatsThemeArtPass
            precondition(effectiveProductionPass == BeatsDetailedThemeArtwork.selectedPass(for: theme), "The zero-valued environment must resolve the reviewed production choice")
#else
            let selectedPass = selectedPassOverride ?? 20
            let effectiveProductionPass = 20
#endif
            let heading = theme == .original ? NSFont.systemFont(ofSize: 32, weight: .semibold) : NSFont(name: theme.headingTypeface, size: 32)
            let body = theme == .original ? NSFont.systemFont(ofSize: 13) : NSFont(name: theme.bodyTypeface, size: 13)
            precondition(heading != nil && body != nil, "Custom named typefaces must actually resolve on the validation Mac")
            let bundledFaces: [MacBeatsAppTheme: String] = [.blueLock: "DelaGothicOne-Regular", .haikyuu: "Teko-Light_Bold", .naruto: "ReggaeOne-Regular"]
            if let expected = bundledFaces[theme] {
                precondition(heading!.fontName == expected, "Bundled theme headings must resolve their real font, not a system fallback")
            }
            headingFaces.insert(heading!.fontName); bodyFaces.insert(body!.fontName)
            precondition(theme.refinementNames.count == 5 && Set(theme.refinementNames).count == 5, "Every theme needs five named cumulative revisions")
            precondition(theme.illustrationFeatures.count >= 6, "Each theme needs at least six narrative visual features, not six standalone props")
#if MACBEATS_ART_DIRECTION_122
            let illustratedMode: (String, ColorScheme, NSAppearance.Name) = theme.prefersLightInterface ? ("light", .light, .aqua) : ("dark", .dark, .darkAqua)
#else
            let illustratedMode: (String, ColorScheme, NSAppearance.Name) = ("dark", .dark, .darkAqua)
#endif
            let modes: [(String, ColorScheme, NSAppearance.Name)] = theme == .original
                ? [("light", .light, .aqua), ("dark", .dark, .darkAqua)] : [illustratedMode]
            for (mode, scheme, appearanceName) in modes {
                let appearance = NSAppearance(named: appearanceName)!
                NSApp.appearance = appearance; window.appearance = appearance
                window.setContentSize(NSSize(width: 1120, height: 790))
                var stages: [[String: Any]] = [], images: [(NSBitmapImageRep, String)] = [], hashes = Set<String>()
                for stage in passes {
                    let host = NSHostingView(rootView: IllustratedThemeSampler(theme: theme).environment(\.beatsThemeArtPass, stage).preferredColorScheme(scheme))
                    mount(host, in: window, size: NSSize(width: 1120, height: 790))
                    let file = "\(slug(theme.rawValue))-\(mode)-v\(String(format: "%02d", stage))-2x.png"
                    let bitmap = try snapshot(host, scale: 2, to: out.appendingPathComponent(file))
                    let revision = (stage - 1) / 4 + 1
                    let changeName = theme.refinementNames[revision - 1]
                    let hash = digest(bitmap); hashes.insert(hash); images.append((bitmap, "R\(revision). \(changeName)")); nativeCaptures += 1
                    var stageRecord: [String: Any] = ["stage": stage, "revision": revision, "change": changeName, "file": file, "sha256": hash]
#if MACBEATS_ART_DIRECTION_122
                    if BeatsDetailedThemeArtwork.supports(theme) {
                        let direction = BeatsThemeArtDirection.candidate(theme: theme, pass: stage)
                        stageRecord["sceneRevision"] = ["revision": direction.revision, "changeName": direction.layoutName]
                    }
#endif
                    stages.append(stageRecord)
                }
                // Captions are outside the sampled UI: labels cannot conceal a
                // duplicate native raster by making only the stage number new.
                precondition(hashes.count == passes.count, "Requested passes must visibly change native content: \(theme.rawValue) \(mode) only \(hashes.count) of \(passes.count)")
                try contact(images, columns: 3, cell: NSSize(width: 560, height: 424), to: out.appendingPathComponent("\(slug(theme.rawValue))-\(mode)-five-revisions.png"))
                if let selected = passes.firstIndex(of: selectedPass) { finals.append((images[selected].0, "\(theme.rawValue) · \(mode) · R\((selectedPass - 1) / 4 + 1)")) }
                var finalVariants: [[String: Any]] = []
                for (width, height, scale) in [(1120, 790, 1), (980, 700, 2)] {
                    window.setContentSize(NSSize(width: width, height: height))
                    let host = NSHostingView(rootView: IllustratedThemeSampler(theme: theme).environment(\.beatsThemeArtPass, selectedPass).preferredColorScheme(scheme))
                    mount(host, in: window, size: NSSize(width: width, height: height))
                    let file = "\(slug(theme.rawValue))-\(mode)-final-\(width)x\(height)-\(scale)x.png"
                    let bitmap = try snapshot(host, scale: CGFloat(scale), to: out.appendingPathComponent(file))
                    precondition(bitmap.pixelsWide == width * scale && bitmap.pixelsHigh == height * scale)
                    precondition(host.fittingSize.width <= CGFloat(width) + 1, "\(theme.rawValue) sampler must fit \(width)×\(height); actual fitting size \(host.fittingSize)")
                    finalVariants.append(["file": file, "width": width, "height": height, "scale": scale, "sha256": digest(bitmap)])
                    nativeCaptures += 1; finalSizeChecks += 1
                }
                let contrasts = contrastEvidence(theme, appearance: appearance)
                var geometry: [[String: Any]] = []
#if MACBEATS_ART_DIRECTION_122
                if BeatsDetailedThemeArtwork.supports(theme) {
                    for size in [CGSize(width: 762, height: 700), .init(width: 902, height: 790), .init(width: 1510, height: 1117)] {
                        for stage in passes {
                            let bounds = BeatsDetailedThemeArtwork.motifBounds(theme: theme, size: size, pass: stage)
                            precondition(bounds.count >= 3 && bounds.allSatisfy { $0.minX.isFinite && $0.minY.isFinite && $0.width.isFinite && $0.height.isFinite && $0.width > 0 && $0.height > 0 }, "\(theme.rawValue) needs at least three finite, authored scene groups")
                            let canvas = CGRect(origin: .zero, size: size)
                            let intersections = bounds.map { $0.intersection(canvas) }
                            precondition(intersections.allSatisfy { !$0.isNull && $0.width > 0 && $0.height > 0 }, "Every authored scene group must visibly intersect the canvas; deliberate cropping is allowed")
                            let largest = bounds.map { max($0.width, $0.height) }.max()!
                            let minimumHero = min(size.width, size.height) * 0.25
                            precondition(largest >= minimumHero, "\(theme.rawValue) needs at least one atmospheric hero at or above 25% of the shortest canvas side: \(largest) < \(minimumHero)")
                            precondition(bounds.allSatisfy { $0.width < size.width * 2 && $0.height < size.height * 2 }, "Scene groups must remain reasonably bounded within twice the canvas dimensions")
                            let area = bounds.reduce(0) { $0 + $1.width * $1.height } / (size.width * size.height)
                            geometry.append(["stage": stage, "revision": (stage - 1) / 4 + 1, "canvas": [size.width, size.height],
                                "largestSceneGroupPoints": largest, "minimumHeroPoints": minimumHero, "deliberateCroppingAllowed": true,
                                "summedBoundsCoverageDiagnosticOnly": area,
                                "sceneGroupBounds": bounds.map { [$0.minX, $0.minY, $0.width, $0.height] },
                                "visibleIntersections": intersections.map { [$0.minX, $0.minY, $0.width, $0.height] }])
                        }
                    }
                }
#endif
                results.append(["theme": theme.rawValue, "appearance": mode, "headingTypeface": theme.headingTypeface, "bodyTypeface": theme.bodyTypeface,
                    "resolvedHeadingTypeface": heading!.fontName, "resolvedBodyTypeface": body!.fontName,
                    "features": theme.illustrationFeatures, "iterations": stages, "distinctRasters": hashes.count, "selectedPass": selectedPass, "effectiveProductionPass": effectiveProductionPass,
                    "contrast": contrasts, "connectedSceneGeometry": geometry, "finalSizeVariants": finalVariants])
                print("PASS \(theme.rawValue) \(mode): \(passes.count) distinct cumulative native revisions + 1x/narrow finals")
            }
        }
        if !finals.isEmpty { try contact(finals, columns: 2, cell: NSSize(width: 672, height: 502), to: out.appendingPathComponent("final-theme-appearances.png")) }
        precondition(headingFaces.count == themes.count && bodyFaces.count == themes.count, "Requested themes must use distinct resolved heading and body faces")
        let report: [String: Any] = ["passed": true, "themes": results, "themeCount": themes.count,
            "appearanceCount": results.count, "nativeDesignCaptures": nativeCaptures, "finalSizeChecks": finalSizeChecks,
            "selectionMode": selectedPassOverride == nil ? "Production per-theme choice" : "Explicit comparison override", "selectedPassOverride": selectedPassOverride ?? 0,
            "requestedPasses": passes, "themeFilter": filter ?? "All", "distinctResolvedHeadingFaces": headingFaces.count, "distinctResolvedBodyFaces": bodyFaces.count,
            "revisionModel": "Five cumulative scene revisions; review passes 4/8/12/16/20 map to revisions 1/2/3/4/5", "selectedRevision": ((selectedPassOverride ?? 20) - 1) / 4 + 1,
            "staticCaptureAnimationClocks": 0, "retinaScale": 2, "productionPreferencesChanged": false,
            "paintTexture": textureEvidence,
            "scope": "Native SwiftUI/Canvas scene construction, typography and surfaces across five cumulative revisions. Each revision is raster-unique before captions. Finite scene bounds, visible intersections and atmospheric hero scale are geometry evidence, not proof of narrative connection or subjective improvement. Actual full-window app views are the primary art-direction criterion; motion lifecycle and actions are checked separately."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("verification.json"))
        print("PASS \(themes.count) themes / \(results.count) appearances × \(passes.count) cumulative native revisions; \(nativeCaptures) actual captures. \(out.path)")
    }
    static func contrastEvidence(_ theme: MacBeatsAppTheme, appearance: NSAppearance) -> [String: Any] {
        var evidence: [String: Any] = [:]
        appearance.performAsCurrentDrawingAppearance {
            let p = theme.palette, backgrounds = [theme.palette.top, theme.palette.bottom, theme.palette.sidebar, theme.palette.card]
            let primary = backgrounds.map { contrast(p.text, $0) }.min()!, muted = backgrounds.map { contrast(p.muted, $0) }.min()!
            precondition(primary >= 4.5, "\(theme.rawValue): primary base text contrast \(primary)")
            precondition(muted >= 4.5, "\(theme.rawValue): secondary base text contrast \(muted)")
            evidence = ["minimumPrimaryBaseContrast": primary, "minimumMutedBaseContrast": muted,
                "resolvedColors": ["top": hex(p.top), "bottom": hex(p.bottom), "sidebar": hex(p.sidebar), "card": hex(p.card), "accent": hex(p.accent), "secondary": hex(p.secondary)],
                "scope": "Resolved semantic/base surfaces; live glass and arbitrary wallpapers require perceptual verification."]
        }
        return evidence
    }
    static func mount<Content: View>(_ host: NSHostingView<Content>, in window: NSWindow, size: NSSize) {
        // Propose the finite screenshot viewport before installing the hosting
        // view. Measuring multiline text from its default zero-sized frame can
        // otherwise promote a very tall intrinsic layout into the window size.
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        window.setContentSize(size)
        host.setFrameSize(size)
        settle(host)
    }
    static func settle(_ view: NSView) { view.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.025)); view.layoutSubtreeIfNeeded() }
    static func slug(_ text: String) -> String { text.lowercased().replacingOccurrences(of: " ", with: "-") }
    static func digest(_ bitmap: NSBitmapImageRep) -> String { SHA256.hash(data: bitmap.representation(using: .png, properties: [:])!).map { String(format: "%02x", $0) }.joined() }
    static func luminance(_ color: NSColor) -> Double {
        let c = color.usingColorSpace(.sRGB)!
        func linear(_ x: CGFloat) -> Double { let v = Double(x); return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }
    static func contrast(_ a: NSColor, _ b: NSColor) -> Double {
        let f = a.usingColorSpace(.sRGB)!, base = b.usingColorSpace(.sRGB)!, alpha = f.alphaComponent
        let resolved = NSColor(srgbRed: f.redComponent * alpha + base.redComponent * (1-alpha), green: f.greenComponent * alpha + base.greenComponent * (1-alpha), blue: f.blueComponent * alpha + base.blueComponent * (1-alpha), alpha: 1)
        let x = luminance(resolved), y = luminance(base); return (max(x,y)+0.05)/(min(x,y)+0.05)
    }
    static func hex(_ color: NSColor) -> String { let c = color.usingColorSpace(.sRGB)!; return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded())) }
    static func snapshot(_ view: NSView, scale: CGFloat, to url: URL) throws -> NSBitmapImageRep {
        let b = view.bounds, bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * scale), pixelsHigh: Int(b.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = b.size; view.cacheDisplay(in: b, to: bitmap); try bitmap.representation(using: .png, properties: [:])!.write(to: url); return bitmap
    }
    static func contact(_ images: [(NSBitmapImageRep, String)], columns: Int, cell: NSSize, to url: URL) throws {
        let size = NSSize(width: CGFloat(columns) * cell.width, height: CGFloat((images.count + columns - 1) / columns) * cell.height)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = size; NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSColor.black.setFill(); NSRect(origin: .zero, size: size).fill()
        for (i, entry) in images.enumerated() {
            let x = CGFloat(i % columns) * cell.width, y = size.height - CGFloat(i / columns + 1) * cell.height
            let tile = NSImage(size: entry.0.size); tile.addRepresentation(entry.0)
            tile.draw(in: NSRect(x: x, y: y + 28, width: cell.width, height: cell.height - 28))
            (entry.1 as NSString).draw(in: NSRect(x: x + 8, y: y + 5, width: cell.width - 16, height: 18), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.white])
        }
        NSGraphicsContext.restoreGraphicsState(); try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }
}
