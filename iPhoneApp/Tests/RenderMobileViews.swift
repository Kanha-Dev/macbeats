import AppKit
import CryptoKit
import Foundation
import SwiftUI
import MacBeatsCore

/// Offline rendering of the actual shared views on macOS. This is not an iOS
/// screenshot, Simulator run, ActivityKit presentation or device FPS benchmark.
@main struct RenderMobileViews {
    struct Evidence: Codable {
        let file: String
        let surface: String
        let style: String
        let content: String
        let logicalWidth: Int
        let logicalHeight: Int
        let scale: Int
        let pixelWidth: Int
        let pixelHeight: Int
        let sha256: String
        let renderStatus: String
    }

    @MainActor
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "build/mobile-foundation/ui-evidence", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var evidence: [Evidence] = []
        let japanese = "星の光が揺れる街で 青い夜空へ 手を伸ばして 新しいリズムを見つけよう"
        let latin = "Extraordinary constellations illuminate every quiet corner of our beautifully unexpected midnight adventure"

        func longTimeline(_ text: String) -> MobileLyricsTimeline {
            let tokens = text.split(separator: " ").map(String.init)
            let words = tokens.enumerated().map { index, text in
                MobileLyricWord(text: text, start: Double(index), end: Double(index) + 0.95, isEstimated: true)
            }
            return MobileLyricsTimeline(track: MobileDemo.track,
                lines: [MobileLyricLine(words: words, start: 0, end: 20, text: text)],
                source: "Original layout fixture · estimated display cues", timingQuality: .estimatedWords)
        }

        func state(_ style: MobileLyricStyle, full: Bool, text: String? = nil) -> MobileStudioState {
            MobileStudioState(track: MobileDemo.track, timeline: text.map(longTimeline) ?? MobileDemo.timeline,
                position: text == nil ? 15.8 : 1.25, lyricPosition: text == nil ? 15.8 : 1.25, isPlaying: false,
                sourceName: "Original demo", status: "Original demo · authored lyric cues, no audio",
                isDemo: true, fullScreenLyrics: full, style: style,
                liveActivityStatus: "Mac preview — real Live Activities require iPhone or iPad",
                canStartLiveActivity: false, canControl: true,
                connectionDetail: "Offline shared-view render")
        }

        func save<V: View>(_ view: V, name: String, surface: String, style: MobileLyricStyle,
                           content: String, width: Int, height: Int, scale: Int) throws {
            let renderer = ImageRenderer(content: view
                .frame(width: CGFloat(width), height: CGFloat(height))
                // Public transaction control avoids forcing a read-only
                // accessibility setting. Paused source fixtures stop doodle
                // schedulers; Reduce Motion itself follows the user's OS.
                .transaction { $0.disablesAnimations = true }
                .environment(\.colorScheme, .dark))
            renderer.scale = CGFloat(scale)
            renderer.isOpaque = true
            guard let image = renderer.cgImage else { throw NSError(domain: "MobileRender", code: 1, userInfo: [NSLocalizedDescriptionKey: "No render: \(name)"]) }
            guard image.width == width * scale, image.height == height * scale else { throw NSError(domain: "MobileRender", code: 2, userInfo: [NSLocalizedDescriptionKey: "Wrong native pixel size: \(name)"]) }
            guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                throw NSError(domain: "MobileRender", code: 3)
            }
            let filename = "\(name)-\(scale)x.png"
            try data.write(to: folder.appendingPathComponent(filename))
            evidence.append(Evidence(file: filename, surface: surface, style: style.rawValue, content: content,
                logicalWidth: width, logicalHeight: height, scale: scale,
                pixelWidth: image.width, pixelHeight: image.height,
                sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                renderStatus: surface == "Studio" ? "limitation: ImageRenderer omits native macOS ScrollView contents; live app check required" : "rendered; visual inspection required"))
        }

        for style in MobileLyricStyle.allCases {
            for scale in [1, 2] {
                for (size, width, height) in [("phone", 390, 844), ("ipad", 1024, 768), ("wide", 1180, 860)] {
                    try save(MobileStudioView(state: state(style, full: false), actions: .init()),
                        name: "studio-\(size)-\(style.rawValue)", surface: "Studio", style: style,
                        content: "original-demo", width: width, height: height, scale: scale)
                }
                try save(MobileStudioView(state: state(style, full: true), actions: .init()),
                    name: "full-landscape-\(style.rawValue)", surface: "Full app", style: style,
                    content: "original-demo", width: 844, height: 390, scale: scale)
                for (language, text) in [("japanese", japanese), ("latin", latin)] {
                    for (size, width, height) in [("phone", 390, 844), ("landscape", 844, 390)] {
                        try save(MobileStudioView(state: state(style, full: true, text: text), actions: .init()),
                            name: "long-\(language)-\(size)-\(style.rawValue)", surface: "Full app", style: style,
                            content: "original-long-\(language)", width: width, height: height, scale: scale)
                    }
                }
                let snapshot = try MobileActivitySnapshot(sessionID: "original-render-session", trackID: MobileDemo.track.id,
                    title: MobileDemo.track.title, artist: MobileDemo.track.artist,
                    currentLine: "Little sparks, go go go", currentWord: "go",
                    nextLine: "And the light comes dancing through", source: "Original demo",
                    timing: "Authored test cues", sampledPosition: 15.8, duration: 48,
                    isPlaying: true, style: style.rawValue,
                    wordTexts: ["Little", "sparks,", "go", "go", "go"], currentWordIndex: 4).prepared()
                guard snapshot.highlightedWordRange() == (snapshot.currentLine as NSString).range(of: "go", options: .backwards) else {
                    throw NSError(domain: "MobileRender", code: 4,
                        userInfo: [NSLocalizedDescriptionKey: "Repeated-word fixture did not select the last source token"])
                }
                for (mode, width, height, fullscreen, lyricMode, stale) in [
                    ("compact", 390, 160, false, false, false),
                    ("lyric-view", 390, 160, false, true, false),
                    ("standby", 422, 195, true, true, false),
                    ("stale", 390, 160, false, true, true)
                ] {
                    try save(MobileActivitySurfaceView(snapshot: snapshot, isStale: stale,
                        isFullscreen: fullscreen, lyricMode: lyricMode)
                        .background(Color(red: 0.045, green: 0.055, blue: 0.08)),
                        name: "activity-\(mode)-\(style.rawValue)", surface: "Activity shared view", style: style,
                        content: stale ? "expired-original-snapshot" : "original-authored-repeated-word-last-token",
                        width: width, height: height, scale: scale)
                }
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(evidence).write(to: folder.appendingPathComponent("manifest.json"))
        // Native NSScrollView does not render in this offscreen mechanism.
        // Keep those files in the manifest with a limitation, but do not show
        // misleading blank Studio screenshots in the delivered gallery.
        let visibleEvidence = evidence.filter { $0.surface != "Studio" }
        let cards = visibleEvidence.map { item in
            "<figure><a href=\"\(item.file)\"><img src=\"\(item.file)\" alt=\"\(item.file)\" loading=\"lazy\"></a><figcaption>\(item.file) · \(item.pixelWidth) × \(item.pixelHeight) pixels</figcaption></figure>"
        }.joined(separator: "\n")
        let html = """
        <!doctype html><meta charset="utf-8"><title>Mac Beats shared mobile view renders</title>
        <style>body{background:#0d1119;color:#eee;font:14px system-ui;margin:28px}main{display:grid;grid-template-columns:repeat(auto-fit,minmax(300px,1fr));gap:20px}figure{margin:0;background:#161c28;border:1px solid #30394a;border-radius:14px;padding:12px}img{width:100%;max-height:570px;object-fit:contain}figcaption{padding-top:10px;color:#a9b6cb;font-size:12px}</style>
        <h1>Mac Beats shared mobile views</h1><p>\(visibleEvidence.count) shared-view macOS renders at 1×/2×. Public animations disabled; app canvases are paused and activity cards use static authored playback samples, including the last of three repeated words. Reduce Motion follows the OS. Original lyrics only; no audio, network artwork, Simulator or physical-device capture.</p><p>18 Studio captures are excluded from this gallery because macOS ImageRenderer omits native ScrollView contents. They remain explicitly marked as limited in manifest.json. The installed Mac preview needs a separate live UI check.</p><main>\(cards)</main>
        """
        try Data(html.utf8).write(to: folder.appendingPathComponent("index.html"))
        let environment: [String: Any] = [
            "platform": "macOS", "renderer": "SwiftUI ImageRenderer", "isIOSDeviceOrSimulator": false,
            "animationsDisabledThroughPublicTransaction": true, "appCanvasFixturesPaused": true,
            "activityFixturesStaticAuthoredPlaybackSamples": true,
            "reduceMotionFollowsOS": true, "osReduceMotion": NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            "totalRenderedFiles": evidence.count, "galleryFiles": visibleEvidence.count,
            "excludedStudioScrollViewCaptures": evidence.count - visibleEvidence.count,
        ]
        try JSONSerialization.data(withJSONObject: environment, options: [.prettyPrinted, .sortedKeys])
            .write(to: folder.appendingPathComponent("render-environment.json"))
        print("Rendered \(evidence.count) shared-view PNGs; exact logical/pixel sizes and SHA-256 in \(folder.path)/manifest.json")
    }
}
