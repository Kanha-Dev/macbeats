import Foundation
import SwiftUI
import CoreText
import MacBeatsCore

struct MobileLyricsCanvas: View {
    var state: MobileStudioState
    var compact: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let metrics = LyricCanvasMetrics(state: state, size: geometry.size, compact: compact,
                previous: adjacentLine(-1)?.text, next: adjacentLine(1)?.text)
            let fontSize = metrics.fontSize
            ZStack {
                if state.style == .constellation {
                    ConstellationField(accent: state.style.accent, playing: state.isPlaying, reduceMotion: reduceMotion)
                } else if state.style == .visual {
                    PulseOrbit(accent: state.style.accent, playing: state.isPlaying, reduceMotion: reduceMotion)
                        .opacity(compact ? 0.3 : 0.55)
                }
                if state.timeline?.timingQuality == .text, let lines = state.timeline?.lines {
                    ScrollView {
                        VStack(spacing: compact ? 12 : 24) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                                Text(line.text)
                                    .font(.system(size: compact ? 19 : max(22, fontSize * 0.6), weight: .medium, design: .rounded))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .multilineTextAlignment(.center)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(compact ? 18 : 30)
                    }
                    .scrollIndicators(.hidden)
                } else {
                    timedLyrics(metrics: metrics)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLyrics)
    }

    private func timedLyrics(metrics: LyricCanvasMetrics) -> some View {
        let fontSize = metrics.fontSize
        return Group {
            if metrics.needsScrolling {
                ScrollView {
                    currentPhrase(fontSize: fontSize)
                        .padding(.horizontal, compact ? 18 : 30)
                        .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
            } else {
        VStack(spacing: compact ? 16 : 26) {
                    if metrics.showsContext, let previous = adjacentLine(-1) {
                        Text(previous.text)
                            .font(.system(size: metrics.contextFontSize, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.31))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 18)
                            .accessibilityHidden(true)
                    }
                    currentPhrase(fontSize: fontSize)
                    if metrics.showsContext, let next = adjacentLine(1) {
                        Text(next.text)
                            .font(.system(size: metrics.contextFontSize, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.23))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 18)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, compact ? 18 : 30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(reduceMotion ? .linear(duration: 0.16) : .spring(response: 0.52, dampingFraction: 0.88), value: state.currentLineIndex)
            }
        }
    }

    @ViewBuilder
    private func currentPhrase(fontSize: Double) -> some View {
        if let line = state.currentLine {
            Group {
                if line.words.isEmpty || state.timeline?.timingQuality == .line {
                    Text(line.text)
                        .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                } else {
                    wordLine(line, fontSize: fontSize)
                }
            }
            .id(state.currentLineIndex)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 9)))
        } else {
            emptyLyrics(fontSize: fontSize)
        }
    }

    private func adjacentLine(_ offset: Int) -> MobileLyricLine? {
        guard let lines = state.timeline?.lines, let current = state.currentLineIndex else { return nil }
        let next = current + offset
        return lines.indices.contains(next) ? lines[next] : nil
    }

    private var accessibilityLyrics: String {
        if let line = state.currentLine { return line.text }
        if let timeline = state.timeline, timeline.timingQuality == .text {
            return "Lyrics text only. No synchronization available. " + timeline.lines.map(\.text).joined(separator: ". ")
        }
        return state.timeline == nil ? "Lyrics are not available" : "Instrumental. No lyric cue at this position."
    }

    private func wordLine(_ line: MobileLyricLine, fontSize: Double) -> some View {
        LyricFlowLayout(spacing: state.style == .simple ? 7 : 9, rowSpacing: 8) {
            ForEach(Array(line.words.enumerated()), id: \.offset) { index, word in
                let cuePosition = state.lyricPosition ?? state.position
                let active = cuePosition >= word.start && cuePosition < word.end
                let past = cuePosition >= word.end
                Text(word.text)
                    .font(.system(size: fontSize, weight: state.style == .visual ? .heavy : .semibold, design: state.style == .constellation ? .serif : .rounded))
                    .foregroundStyle(active ? activeTextColor : (past ? Color.white.opacity(0.9) : Color.white.opacity(0.38)))
                    .padding(.horizontal, state.style == .visual ? 8 : 2)
                    .padding(.vertical, state.style == .visual ? 5 : 3)
                    .background {
                        if state.style == .visual {
                            RoundedRectangle(cornerRadius: fontSize * 0.19, style: .continuous)
                                .fill(active ? state.style.accent : .clear)
                        }
                    }
                    .shadow(color: active && state.style == .constellation ? state.style.accent.opacity(0.6) : .clear, radius: 12)
                    .scaleEffect(active && state.style != .simple && !reduceMotion ? 1.045 : 1)
                    .offset(y: active && state.style == .constellation && !reduceMotion ? -3 : 0)
                    .animation(reduceMotion ? .linear(duration: 0.13) : .spring(response: 0.28, dampingFraction: 0.8), value: active)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("lyric-word-\(index)")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var activeTextColor: Color { state.style == .visual ? Color(red: 0.035, green: 0.13, blue: 0.12) : state.style.accent }

    private func emptyLyrics(fontSize: Double) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "quote.bubble")
                .font(.system(size: compact ? 25 : 36, weight: .light))
                .foregroundStyle(state.style.accent.opacity(0.8))
            Text(state.track == nil ? "Your next song,\nin a new light." : (state.timeline == nil ? "Listening for lyrics" : "Instrumental"))
                .font(.system(size: min(fontSize, 34), weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)
            if !compact {
                Text(state.track == nil ? "Connect a source or try the original demo." : (state.timeline == nil ? state.status : "No lyric cue at this position"))
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.48))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(20)
    }
}

/// Fits the current phrase to BOTH available axes. Native font measurements keep
/// Latin and Japanese content readable without allocating a raster text snapshot.
private struct LyricCanvasMetrics {
    let fontSize: Double
    let showsContext: Bool
    let needsScrolling: Bool
    var contextFontSize: Double { max(13, min(24, fontSize * 0.39)) }

    private final class CacheEntry {
        let metrics: LyricCanvasMetrics
        init(_ metrics: LyricCanvasMetrics) { self.metrics = metrics }
    }

    @MainActor private static let cache: NSCache<NSString, CacheEntry> = {
        let cache = NSCache<NSString, CacheEntry>()
        cache.countLimit = 96
        return cache
    }()

    @MainActor
    init(state: MobileStudioState, size: CGSize, compact: Bool, previous: String?, next: String?) {
        let content = [state.style.rawValue, state.timeline?.timingQuality.rawValue ?? "none",
            String(Double(size.width)), String(Double(size.height)), compact ? "compact" : "full",
            state.currentLine?.text ?? "", previous ?? "", next ?? ""]
            + (state.currentLine?.words.map(\.text) ?? [])
        // Length prefixes prevent collisions when actual lyric tokens contain
        // punctuation or separators. Playback position intentionally isn't a key.
        let key = content.map { "\($0.utf8.count):\($0)" }.joined() as NSString
        if let hit = Self.cache.object(forKey: key) {
            self = hit.metrics
            return
        }
        self.init(uncachedState: state, size: size, compact: compact, previous: previous, next: next)
        Self.cache.setObject(CacheEntry(self), forKey: key)
    }

    private init(uncachedState state: MobileStudioState, size: CGSize, compact: Bool, previous: String?, next: String?) {
        let width = max(1, size.width - (compact ? 36 : 60))
        let height = max(1, size.height - 12)
        let preferred = min(compact ? 32 : 70, max(compact ? 19 : 26, size.width * (compact ? 0.067 : 0.079)))
        guard let line = state.currentLine else {
            fontSize = preferred; showsContext = false; needsScrolling = false
            return
        }
        let text = line.words.isEmpty ? line.text.split(separator: " ").map(String.init) : line.words.map(\.text)
        let reference = CTFontCreateUIFontForLanguage(.system, 100, nil)!
        func units(_ value: String) -> Double {
            let attributed = NSAttributedString(string: value, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): reference])
            return CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil) / 100
        }
        // Rounded heavy and serif faces vary slightly from the reference face;
        // reserve a small width margin instead of risking footer clipping.
        let wordUnits = text.map { units($0) * (state.style == .visual ? 1.14 : 1.10) }
        let contextUnits = [previous, next].compactMap { $0 }.map(units)
        let wordPadding = state.style == .visual ? 16.0 : 4.0
        let verticalPadding = state.style == .visual ? 10.0 : 6.0
        let spacing = state.style == .simple ? 7.0 : 9.0

        func phraseHeight(_ font: Double) -> Double {
            let rowHeight = font * 1.32 + verticalPadding
            var total = 0.0, rowWidth = 0.0, rowMaximum = 0.0
            for unit in wordUnits {
                let naturalWidth = unit * font + wordPadding
                let wordWidth = min(width, naturalWidth)
                let wordHeight = max(1, ceil(naturalWidth / width)) * rowHeight
                let addition = wordWidth + (rowWidth == 0 ? 0 : spacing)
                if rowWidth > 0 && rowWidth + addition > width {
                    total += rowMaximum + 8
                    rowWidth = 0; rowMaximum = 0
                }
                rowWidth += wordWidth + (rowWidth == 0 ? 0 : spacing)
                rowMaximum = max(rowMaximum, wordHeight)
            }
            return total + rowMaximum
        }
        func contextHeight(_ font: Double) -> Double {
            let contextSize = max(13, min(24, font * 0.39))
            let textHeight = contextUnits.reduce(0) { $0 + min(2, max(1, ceil($1 * contextSize / max(1, width - 36)))) * contextSize * 1.32 }
            return textHeight + Double(contextUnits.count) * 26
        }
        // Keep context only when the actual phrase still has comfortable type.
        if !compact && height >= 230 && !contextUnits.isEmpty {
            var font = preferred
            while font >= 26 {
                if phraseHeight(font) + contextHeight(font) <= height {
                    fontSize = font; showsContext = true; needsScrolling = false
                    return
                }
                font -= 1
            }
        }
        var font = preferred
        let minimum = compact ? 17.0 : 20.0
        while font > minimum && phraseHeight(font) > height { font -= 1 }
        fontSize = max(minimum, font)
        showsContext = false
        needsScrolling = phraseHeight(fontSize) > height
    }
}

/// A native wrapping layout: uses available width rather than forcing one word per line.
struct LyricFlowLayout: Layout {
    var spacing: CGFloat
    var rowSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? 600, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.map(\.height).reduce(0, +) + CGFloat(max(0, rows.count - 1)) * rowSpacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX + max(0, (bounds.width - row.width) / 2)
            for index in row.indices {
                let size = constrainedSize(subviews[index], width: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + rowSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var result: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = constrainedSize(subviews[index], width: width)
            let addition = size.width + (current.indices.isEmpty ? 0 : spacing)
            if current.width + addition > width && !current.indices.isEmpty {
                result.append(current)
                current = Row()
            }
            current.width += size.width + (current.indices.isEmpty ? 0 : spacing)
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { result.append(current) }
        return result
    }

    private func constrainedSize(_ subview: LayoutSubview, width: CGFloat) -> CGSize {
        let natural = subview.sizeThatFits(.unspecified)
        return natural.width > width ? subview.sizeThatFits(ProposedViewSize(width: max(1, width), height: nil)) : natural
    }
}

struct ConstellationField: View {
    var accent: Color
    var playing: Bool
    var reduceMotion: Bool

    private let stars: [CGPoint] = [CGPoint(x: 0.07, y: 0.21), CGPoint(x: 0.22, y: 0.10), CGPoint(x: 0.36, y: 0.29), CGPoint(x: 0.55, y: 0.11), CGPoint(x: 0.78, y: 0.22), CGPoint(x: 0.92, y: 0.08), CGPoint(x: 0.13, y: 0.75), CGPoint(x: 0.31, y: 0.86), CGPoint(x: 0.53, y: 0.72), CGPoint(x: 0.76, y: 0.88), CGPoint(x: 0.93, y: 0.70)]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion || !playing)) { context in
            let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas { drawing, size in
                let points = stars.enumerated().map { index, point in
                    CGPoint(x: point.x * size.width + sin(time * 0.35 + Double(index)) * 4, y: point.y * size.height + cos(time * 0.3 + Double(index)) * 5)
                }
                for index in 1..<points.count where index != 6 {
                    var path = Path()
                    path.move(to: points[index - 1])
                    path.addLine(to: points[index])
                    drawing.stroke(path, with: .color(accent.opacity(0.19)), lineWidth: 0.8)
                }
                for (index, point) in points.enumerated() {
                    let radius = 1.5 + (sin(time * 0.8 + Double(index)) + 1) * 0.7
                    let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
                    drawing.fill(Path(ellipseIn: rect), with: .color(accent.opacity(0.85)))
                    drawing.fill(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(accent.opacity(0.07)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct PulseOrbit: View {
    var accent: Color
    var playing: Bool
    var reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion || !playing)) { context in
            let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas { drawing, size in
                for index in 0..<3 {
                    let center = CGPoint(x: size.width * (index == 1 ? 0.82 : 0.15), y: size.height * (index == 1 ? 0.77 : 0.22))
                    let radius = CGFloat(30 + index * 24) + CGFloat(sin(time * 0.6 + Double(index)) * 5)
                    let rectangle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    drawing.stroke(Path(ellipseIn: rectangle), with: .color(accent.opacity(0.16)), lineWidth: 1)
                    let angle = time * 0.26 + Double(index) * 1.8
                    let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                    drawing.fill(Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)), with: .color(accent.opacity(0.55)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
