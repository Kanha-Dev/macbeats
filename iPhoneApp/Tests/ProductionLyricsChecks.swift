import Foundation

// A standalone runner because Apple's Command Line Tools omit XCTest/Testing.
// Compile this file together with LyricsModels.swift; no full Xcode is needed.
@MainActor
private enum Checks {
    static var failures = 0
    static func fail(_ message: String, file: String, line: Int) {
        failures += 1
        print("FAIL \(file):\(line): \(message)")
    }
}

private enum MissingValue: Error { case nilValue }

@MainActor
private func XCTUnwrap<T>(_ value: T?) throws -> T {
    guard let value else { throw MissingValue.nilValue }
    return value
}

@MainActor
private func XCTAssertTrue(_ value: Bool, file: String = #fileID, line: Int = #line) {
    if !value { Checks.fail("expected true", file: file, line: line) }
}

@MainActor
private func XCTAssertFalse(_ value: Bool, file: String = #fileID, line: Int = #line) {
    if value { Checks.fail("expected false", file: file, line: line) }
}

@MainActor
private func XCTAssertNil<T>(_ value: T?, file: String = #fileID, line: Int = #line) {
    if value != nil { Checks.fail("expected nil", file: file, line: line) }
}

@MainActor
private func XCTAssertNotNil<T>(_ value: T?, file: String = #fileID, line: Int = #line) {
    if value == nil { Checks.fail("unexpected nil", file: file, line: line) }
}

@MainActor
private func XCTAssertEqual<T: Equatable>(_ actual: T, _ expected: T, file: String = #fileID, line: Int = #line) {
    if actual != expected { Checks.fail("\(actual) != \(expected)", file: file, line: line) }
}

@MainActor
private func XCTAssertEqual(_ actual: Double, _ expected: Double, accuracy: Double, file: String = #fileID, line: Int = #line) {
    if !actual.isFinite || abs(actual - expected) > accuracy { Checks.fail("\(actual) != \(expected) ±\(accuracy)", file: file, line: line) }
}

@MainActor
private func XCTAssertGreaterThan<T: Comparable>(_ actual: T, _ expected: T, file: String = #fileID, line: Int = #line) {
    if actual <= expected { Checks.fail("\(actual) <= \(expected)", file: file, line: line) }
}

@MainActor
final class LyricsTests {
    func testYRCKeepsAbsoluteMillisecondsAndWordGaps() throws {
        let lyric = try XCTUnwrap(LyricsParser.yrc("""
        {"t":0,"c":[{"tx":"metadata"}]}
        [12000,3000](12100,400,0)Lanterns (12800,500,0)glow
        [17000,2000](17000,300,0)Home (17500,900,0)again
        """))
        XCTAssertTrue(lyric.isWordSynced)
        XCTAssertEqual(lyric.lines.count, 2)
        XCTAssertEqual(lyric.words[0].start, 12.1, accuracy: 0.001)
        XCTAssertEqual(lyric.words[0].end, 12.5, accuracy: 0.001)
        XCTAssertEqual(lyric.words[1].start, 12.8, accuracy: 0.001)
        XCTAssertEqual(lyric.lines[0].end, 15, accuracy: 0.001)
    }

    func testYRCAllowsParenthesesInActualWords() throws {
        let lyric = try XCTUnwrap(LyricsParser.yrc("[1000,1000](1000,500,0)Echo (soft) (1500,500,0)stays"))
        XCTAssertEqual(lyric.words.map(\.text), ["Echo", "(soft)", "stays"])
        XCTAssertFalse(lyric.isWordSynced)
        XCTAssertEqual(lyric.lines[0].text, "Echo (soft) stays")
    }

    func testYRCRejectsInvalidAndOutOfLineWordTiming() {
        XCTAssertNil(LyricsParser.yrc("[1000,500](9000,300,0)Wrong"))
        XCTAssertNil(LyricsParser.yrc("[1000,0](1000,0,0)Still"))
        XCTAssertNil(LyricsParser.yrc("not timed at all"))
    }

    func testLRCRepeatsLinesAndUsesBlankTimestampAsBoundary() throws {
        let lyric = try XCTUnwrap(LyricsParser.lrc("""
        [00:01.00][00:05.50]Lanterns glow
        [00:08.00]
        """, duration: 100))
        XCTAssertFalse(lyric.isWordSynced)
        XCTAssertEqual(lyric.lines.map(\.start), [1, 5.5])
        XCTAssertEqual(lyric.lines[1].end, 8)
        XCTAssertEqual(lyric.lines.map(\.text), ["Lanterns glow", "Lanterns glow"])
        XCTAssertTrue(lyric.source.contains("estimated"))
    }

    func testLRCOffsetPositiveDisplaysEarlierAndKeepsMilliseconds() throws {
        let lyric = try XCTUnwrap(LyricsParser.lrc("[offset:250]\n[01:02.345]Tiny signal\n[01:04.000]"))
        XCTAssertEqual(lyric.lines[0].start, 62.095, accuracy: 0.0001)
        XCTAssertEqual(lyric.lines[0].end, 63.75, accuracy: 0.0001)
    }

    func testEnhancedLRCPreservesDelayBeforeFirstWord() throws {
        let lyric = try XCTUnwrap(LyricsParser.lrc("[00:01.00]<00:01.25>Small <00:02.00>lights\n[00:03.00]"))
        XCTAssertTrue(lyric.isWordSynced)
        XCTAssertEqual(lyric.words[0].start, 1.25)
        XCTAssertEqual(lyric.words[0].end, 2)
        XCTAssertEqual(lyric.words[1].end, 3)
    }

    func testEnhancedLRCRepeatedLineMovesWordTimesByLineDifference() throws {
        let lyric = try XCTUnwrap(LyricsParser.lrc("[00:01.00][00:10.00]<00:01.25>Small <00:02.00>lights\n[00:12.00]"))
        XCTAssertEqual(lyric.lines[1].words[0].start, 10.25)
        XCTAssertEqual(lyric.lines[1].words[1].start, 11)
    }

    func testMalformedLRCDoesNotCreateInventedLyrics() {
        XCTAssertNil(LyricsParser.lrc("[ar:Someone]\n[ti:Example]\nplain text"))
        XCTAssertNil(LyricsParser.lrc("[00:99.10]Impossible"))
        XCTAssertNil(LyricsParser.lrc("[00:01.00]\n[00:02.00]"))
    }

    func testLyricsfileRealWordsAndInferredMissingEnd() throws {
        let lyric = try XCTUnwrap(LyricsParser.lyricsfile("""
        version: '1.0'
        metadata:
          title: Original test
        lines:
          - text: Lanterns don't fade
            start_ms: 1200
            end_ms: 3000
            words:
              - text: 'Lanterns '
                start_ms: 1200
              - text: "don't "
                start_ms: 1800
                end_ms: 2200
              - text: 'fade'
                start_ms: 2500
                end_ms: 3000
        plain: |
          Lanterns don't fade
        """))
        XCTAssertTrue(lyric.isWordSynced)
        XCTAssertEqual(lyric.words.map(\.text), ["Lanterns", "don't", "fade"])
        XCTAssertEqual(lyric.words[0].end, 1.8)
        XCTAssertEqual(lyric.words[2].start, 2.5)
        XCTAssertEqual(lyric.lines[0].end, 3)
    }

    func testLyricsfileAcceptsSerdeYAMLUnindentedSequences() throws {
        let lyric = try XCTUnwrap(LyricsParser.lyricsfile("""
        version: '1.0'
        lines:
        - start_ms: 2000
          end_ms: 4000
          words:
          - text: 'It''s '
            start_ms: 2100
          - text: calm
            start_ms: 3000
            end_ms: 4000
        """))
        XCTAssertEqual(lyric.words.map(\.text), ["It's", "calm"])
        XCTAssertEqual(lyric.words[0].start, 2.1)
    }

    func testLyricsfileRejectsAliasesAndMissingWordStarts() {
        XCTAssertNil(LyricsParser.lyricsfile("""
        lines:
        - start_ms: 1000
          words:
          - text: *borrowed
            start_ms: 1000
            end_ms: 2000
        """))
        XCTAssertNil(LyricsParser.lyricsfile("""
        lines:
        - start_ms: 1000
          words:
          - text: Unknown
            end_ms: 2000
        """))
    }

    func testMatchingRejectsWrongSongArtistAndDuration() {
        let request = LyricsTrackRequest(title: "Lantern Road", artist: "Quiet Maps", duration: 200)
        XCTAssertNil(LyricsMatch.score(request: request, title: "Lantern Road Live", artist: "Quiet Maps", duration: 200))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Lantern Road", artist: "Different Artist", duration: 200))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Lantern Road", artist: "Quiet Mornings", duration: 200))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Lantern Road", artist: "Quiet Maps", duration: 245))
    }

    func testMatchingNormalizesYouTubeLabelsButPreservesVersions() {
        let request = LyricsTrackRequest(title: "Lántern Road (Official Audio)", artist: "Quiet Maps - Topic", duration: 200)
        XCTAssertNotNil(LyricsMatch.score(request: request, title: "Lantern Road", artist: "Quiet Maps", duration: 201))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Lantern Road (Remix)", artist: "Quiet Maps", duration: 200))
        let live = LyricsTrackRequest(title: "Lantern Road (Official Live Video)", artist: "Quiet Maps", duration: 200)
        XCTAssertNil(LyricsMatch.score(request: live, title: "Lantern Road", artist: "Quiet Maps", duration: 200))
    }

    func testDurationAgreementRanksExactRecordingHigher() throws {
        let request = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: 200)
        let exact = try XCTUnwrap(LyricsMatch.score(request: request, title: "Signal", artist: "Paper Moon", duration: 200))
        let near = try XCTUnwrap(LyricsMatch.score(request: request, title: "Signal", artist: "Paper Moon", duration: 201.5))
        XCTAssertGreaterThan(exact, near)
    }

    func testLongTitlesCannotHideWrongEdition() {
        let title = "Every Little Lantern Along The Road At Night"
        let request = LyricsTrackRequest(title: title, artist: "Quiet Maps", duration: 200)
        for variant in ["Live", "Remix", "Slowed", "Sped Up", "Redux", "Acoustic", "Instrumental"] {
            XCTAssertNil(LyricsMatch.score(request: request, title: title + " (" + variant + ")", artist: "Quiet Maps", duration: 200))
        }
        let long = LyricsTrackRequest(title: "Every little lantern along the winding road lights up the valley until the morning comes again", artist: "Quiet Maps", duration: 200)
        XCTAssertNil(LyricsMatch.score(request: long, title: long.title + " Live", artist: "Quiet Maps", duration: 200))
    }

    func testRemixerIdentityAndDelimiterNormalization() {
        let request = LyricsTrackRequest(title: "Lantern Road (DJ North Remix)", artist: "Quiet Maps", duration: 200)
        XCTAssertNotNil(LyricsMatch.score(request: request, title: "Lantern Road - DJ North Mix", artist: "Quiet Maps", duration: 200))
        XCTAssertNotNil(LyricsMatch.score(request: request, title: "Lantern Road DJ North Remix", artist: "Quiet Maps", duration: 200))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Lantern Road (DJ South Remix)", artist: "Quiet Maps", duration: 200))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Lantern Road (Remix)", artist: "Quiet Maps", duration: 200))
    }

    func testSpeedVariantSynonymsKeepTheirOwnTimeline() {
        let slow = LyricsTrackRequest(title: "Lantern Road (Slowed + Reverb)", artist: "Quiet Maps", duration: 240)
        XCTAssertNotNil(LyricsMatch.score(request: slow, title: "Lantern Road - Slowed Down and Reverb", artist: "Quiet Maps", duration: 240))
        XCTAssertNil(LyricsMatch.score(request: slow, title: "Lantern Road", artist: "Quiet Maps", duration: 200))
        XCTAssertNil(LyricsMatch.score(request: slow, title: "Lantern Road (Sped Up)", artist: "Quiet Maps", duration: 240))
        let fast = LyricsTrackRequest(title: "Lantern Road (Sped-Up)", artist: "Quiet Maps", duration: 170)
        XCTAssertNotNil(LyricsMatch.score(request: fast, title: "Lantern Road - Speed Up", artist: "Quiet Maps", duration: 170))
        XCTAssertNil(LyricsMatch.score(request: fast, title: "Lantern Road", artist: "Quiet Maps", duration: 170))
    }

    func testFeaturedCreditsAndKnownArtistPrefix() {
        let request = LyricsTrackRequest(title: "Quiet Maps - Lantern Road (feat. Paper Moon) [Official Audio]", artist: "Quiet Maps & Paper Moon", duration: 200)
        XCTAssertNotNil(LyricsMatch.score(request: request, title: "Lantern Road", artist: "Quiet Maps feat. Paper Moon", duration: 200))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Lantern Road", artist: "Quiet Mornings", duration: 200))
        XCTAssertEqual(LyricsMatch.searchArtist("Quiet Maps feat. Paper Moon"), "Quiet Maps")
    }

    func testVersionOnlyInSingleAlbumName() {
        let request = LyricsTrackRequest(title: "Lantern Road (Redux)", artist: "Quiet Maps", duration: 200)
        XCTAssertNotNil(LyricsMatch.score(request: request, title: "Lantern Road", artist: "Quiet Maps", duration: 200, album: "Lantern Road (Redux)"))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Lantern Road", artist: "Quiet Maps", duration: 200, album: "Other Song (Redux)"))
        let albumEdition = LyricsTrackRequest(title: "Lantern Road", artist: "Quiet Maps", album: "Lantern Road (Redux)", duration: 200)
        XCTAssertNil(LyricsMatch.score(request: albumEdition, title: "Lantern Road", artist: "Quiet Maps", duration: 200))
    }

    func testVideoMetadataAlternateKeepsBaseAndActualEdition() {
        let request = LyricsTrackRequest(title: "JAB TAK (REDUX)", artist: "Armaan Malik", duration: 210.861, mediaID: "K-Ts-NFR62o")
        XCTAssertEqual(LyricsMatch.videoTitleCandidate("JAB TAK Full Video | M.S. DHONI -THE UNTOLD STORY | Armaan Malik, Amaal Mallik |Sushant Singh Rajput", request: request), "JAB TAK")
        XCTAssertNil(LyricsMatch.videoTitleCandidate("A Different Song Full Video | Armaan Malik", request: request))
        let variant = LyricsTrackRequest(title: "Lantern Road (Slowed)", artist: "Quiet Maps", duration: 240)
        let candidate = LyricsMatch.videoTitleCandidate("Lantern Road Full Audio | Slowed + Reverb", request: variant)
        XCTAssertEqual(candidate.map { LyricsMatch.titleIdentity($0).versions }, ["slowed reverb"])
    }

    func testVideoAlternateDurationRequiresNearExactRecording() {
        let request = LyricsTrackRequest(title: "Jab Tak", artist: "Armaan Malik", duration: 210.861)
        XCTAssertNotNil(LyricsMatch.score(request: request, title: "Jab Tak", artist: "Armaan Malik", duration: 210.912653, maximumDurationDifference: 1))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Jab Tak", artist: "Armaan Malik", duration: 218.776, maximumDurationDifference: 1))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Jab Tak", artist: "Armaan Malik", duration: 212, maximumDurationDifference: 1))
        XCTAssertNil(LyricsMatch.score(request: request, title: "Jab Tak", artist: "Armaan Malik", duration: nil, maximumDurationDifference: 1))
    }

    func testTimingQualityRejectsWrongTimelineAndPreservesGaps() {
        let valid = TimedLyrics(lines: [.init(words: [.init(text: "Lantern", start: 2, end: 3), .init(text: "glow", start: 4, end: 5)], start: 2, end: 5)], source: "Original test", isWordSynced: true)
        XCTAssertTrue(LyricsTimingQuality.isUsable(valid, duration: 10))
        XCTAssertFalse(LyricsTimingQuality.isUsable(valid, duration: 2))
        let invalid = TimedLyrics(lines: [.init(words: [.init(text: "Lantern", start: .nan, end: 3)], start: 2, end: 3)], source: "Original test", isWordSynced: true)
        XCTAssertFalse(LyricsTimingQuality.isUsable(invalid, duration: 10))
    }

    func testLineOnlyLyricsfileMarkedEstimated() throws {
        let lyric = try XCTUnwrap(LyricsParser.lyricsfile("""
        version: '1.0'
        lines:
        - text: 'Morning glow'
          start_ms: 1000
          end_ms: 3000
        """))
        XCTAssertFalse(lyric.isWordSynced)
        XCTAssertEqual(lyric.words.map(\.text), ["Morning", "glow"])
        XCTAssertEqual(lyric.lines[0].end, 3)
    }

    func testImportedYRCOverridesAndPersistsAcrossMetadataChange() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = directory.appendingPathComponent("Lyrics")
        let request = LyricsTrackRequest(title: "Morning Glow", artist: "Quiet Maps", duration: 10, mediaID: "AbCdEfGhI01")
        let provider = LyricsProvider(cacheDirectory: cache)
        let imported = try await provider.importLyrics(data: Data("[1000,1000](1000,500,0)Morning (1500,500,0)glow".utf8), format: ".YRC", for: request)
        XCTAssertTrue(imported.isWordSynced)
        let restarted = LyricsProvider(cacheDirectory: cache)
        let changed = LyricsTrackRequest(title: "Morning Glow Full Video", artist: "Updated artist label", duration: 10, mediaID: "AbCdEfGhI01")
        let persisted = try await restarted.lyrics(for: changed, forceRefresh: true)
        XCTAssertEqual(persisted?.words.map(\.text), ["Morning", "glow"])
        XCTAssertEqual(persisted?.source, "Imported YRC · word timing")
    }

    func testInvalidImportPreservesExistingAndRemovalClearsOverride() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"))
        let request = LyricsTrackRequest(title: "Morning Glow", artist: "Quiet Maps", duration: 10, mediaID: "AbCdEfGhI02")
        _ = try await provider.importLyrics(data: Data("[00:01.00]Morning glow\n[00:03.00]".utf8), format: "lrc", for: request)
        do {
            _ = try await provider.importLyrics(data: Data("No timestamps here".utf8), format: "lrc", for: request)
            XCTAssertTrue(false)
        } catch { }
        let retained = try await provider.lyrics(for: request, forceRefresh: true)
        XCTAssertEqual(retained?.words.map(\.text), ["Morning", "glow"])
        XCTAssertFalse(retained?.isWordSynced ?? true)
        try await provider.removeOverride(for: request)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("Overrides").path)
        XCTAssertEqual(files.count, 0)
    }

    func testMetadataOverridesKeepNamedRemixesSeparate() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"))
        let first = LyricsTrackRequest(title: "Morning Glow (DJ North Remix)", artist: "Quiet Maps", duration: 10)
        let second = LyricsTrackRequest(title: "Morning Glow (DJ South Remix)", artist: "Quiet Maps", duration: 10)
        let data = Data("[1000,1000](1000,500,0)Morning (1500,500,0)glow".utf8)
        _ = try await provider.importLyrics(data: data, format: "yrc", for: first)
        _ = try await provider.importLyrics(data: data, format: "yrc", for: second)
        var files = try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("Overrides").path)
        XCTAssertEqual(files.count, 2)
        try await provider.removeOverride(for: first)
        files = try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("Overrides").path)
        XCTAssertEqual(files.count, 1)
        let remaining = try await provider.lyrics(for: second)
        XCTAssertNotNil(remaining)
    }

    func testEstimatedTokenBoundariesPreserveLanguageAndPunctuation() {
        XCTAssertEqual(LyricsParser.estimatedTokens("Don’t stop, now!"), ["Don’t", "stop,", "now!"])
        XCTAssertEqual(LyricsParser.estimatedTokens("Wait — then go"), ["Wait—", "then", "go"])
        XCTAssertEqual(LyricsParser.estimatedTokens("He said \"hello\""), ["He", "said", "\"hello\""])
        let chinese = "微光照着回家的路。"
        let tokens = LyricsParser.estimatedTokens(chinese)
        XCTAssertTrue(tokens.count > 1)
        XCTAssertEqual(tokens.joined(), chinese)
        XCTAssertEqual(LyricsParser.estimatedTokens("आँखों में रोशनी है।").joined(separator: " "), "आँखों में रोशनी है।")
        XCTAssertEqual(LyricsParser.estimatedTokens("♪ — ♪"), [])
    }

    func testEstimatedPunctuationDoesNotConsumeSungWordTime() throws {
        let plain = try XCTUnwrap(LyricsParser.lrc("[00:01.00]Hello world\n[00:03.00]"))
        let punctuated = try XCTUnwrap(LyricsParser.lrc("[00:01.00]Hello, world!\n[00:03.00]"))
        XCTAssertEqual(plain.words.map(\.start), punctuated.words.map(\.start))
        XCTAssertEqual(plain.words.map(\.end), punctuated.words.map(\.end))
        XCTAssertFalse(punctuated.isWordSynced)
    }

    func testCandidateWinnerPrioritizesTrueTimingThenRecordingMatch() {
        let line = LyricLine(words: [.init(text: "Original", start: 1, end: 2)], start: 1, end: 2)
        let estimated = TimedLyrics(lines: [line], source: "Estimated", isWordSynced: false)
        let word = TimedLyrics(lines: [line], source: "True", isWordSynced: true)
        let weakWord = LyricsCandidate(lyrics: word, matchScore: 8, recordedDuration: 10.5)
        let exactLine = LyricsCandidate(lyrics: estimated, matchScore: 9.2, recordedDuration: 10)
        XCTAssertEqual(LyricsCandidateSelection.best([exactLine, weakWord])?.lyrics.source, "True")
        let exactWord = LyricsCandidate(lyrics: .init(lines: [line], source: "Exact word", isWordSynced: true), matchScore: 9.2, recordedDuration: 10)
        XCTAssertEqual(LyricsCandidateSelection.best([weakWord, exactWord])?.lyrics.source, "Exact word")
        let request = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: 10)
        XCTAssertFalse(LyricsCandidateSelection.canFinishEarly(weakWord, for: request))
        XCTAssertTrue(LyricsCandidateSelection.canFinishEarly(exactWord, for: request))
    }

    func testStableVideoCacheIdentityRejectsEditionCoverAndDurationChanges() {
        let original = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", album: "First release", duration: 10, mediaID: "AbCdEfGhI03")
        let relabeled = LyricsTrackRequest(title: "Signal (Official Audio)", artist: "Paper Moon - Topic", album: "Compilation", duration: 10.2, mediaID: "AbCdEfGhI03")
        XCTAssertTrue(LyricsCacheIdentity.canReuse(stored: original, for: relabeled))
        XCTAssertFalse(LyricsCacheIdentity.canReuse(stored: original, for: .init(title: "Signal (DJ North Remix)", artist: "Paper Moon", duration: 10, mediaID: "AbCdEfGhI03")))
        XCTAssertFalse(LyricsCacheIdentity.canReuse(stored: original, for: .init(title: "Signal", artist: "Different singer", duration: 10, mediaID: "AbCdEfGhI03")))
        XCTAssertFalse(LyricsCacheIdentity.canReuse(stored: original, for: .init(title: "Signal", artist: "Paper Moon", duration: 13, mediaID: "AbCdEfGhI03")))
        XCTAssertFalse(LyricsCacheIdentity.canReuse(stored: original, for: .init(title: "Signal", artist: "Paper Moon", duration: 10, mediaID: "AbCdEfGhI04")))
    }

    func testPlaybackIdentityKeepsHarmlessLabelsAndDurationStable() {
        let original = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: nil, mediaID: "AbCdEfGhI03")
        let updated = LyricsTrackRequest(title: "SIGNAL [Official Video]", artist: "paper   moon - Topic", album: "Compilation", duration: 200, mediaID: "AbCdEfGhI03")
        XCTAssertEqual(original.playbackIdentity, updated.playbackIdentity)
        let feature = LyricsTrackRequest(title: "Signal", artist: "Paper Moon feat. Quiet Maps", mediaID: "AbCdEfGhI03")
        let reordered = LyricsTrackRequest(title: "Signal", artist: "Quiet Maps & Paper Moon", mediaID: "AbCdEfGhI03")
        XCTAssertEqual(feature.playbackIdentity, reordered.playbackIdentity)
    }

    func testPlaybackIdentityDistinguishesNamedEditionsAndPerformers() {
        let original = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", mediaID: "AbCdEfGhI03")
        for title in ["Signal (DJ North Remix)", "Signal (Live)", "Signal (Slowed)"] {
            XCTAssertFalse(original.playbackIdentity == LyricsTrackRequest(title: title, artist: "Paper Moon", mediaID: "AbCdEfGhI03").playbackIdentity)
        }
        XCTAssertFalse(original.playbackIdentity == LyricsTrackRequest(title: "Signal", artist: "Different Singer", mediaID: "AbCdEfGhI03").playbackIdentity)
        let north = LyricsTrackRequest(title: "Signal (DJ North Remix)", artist: "Paper Moon", mediaID: "AbCdEfGhI03")
        let south = LyricsTrackRequest(title: "Signal (DJ South Remix)", artist: "Paper Moon", mediaID: "AbCdEfGhI03")
        XCTAssertFalse(north.playbackIdentity == south.playbackIdentity)
    }

    func testPlaybackIdentityUsesAlbumEditionAndVideoID() {
        let title = LyricsTrackRequest(title: "Signal (Redux)", artist: "Paper Moon", mediaID: "AbCdEfGhI03")
        let album = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", album: "Signal (Redux)", mediaID: "AbCdEfGhI03")
        XCTAssertEqual(title.playbackIdentity, album.playbackIdentity)
        XCTAssertFalse(album.playbackIdentity == LyricsTrackRequest(title: "Signal", artist: "Paper Moon", mediaID: "AbCdEfGhI03").playbackIdentity)
        XCTAssertFalse(title.playbackIdentity == LyricsTrackRequest(title: "Signal (Redux)", artist: "Paper Moon", mediaID: "AbCdEfGhI04").playbackIdentity)
    }

    func testSourceLineTextAndOldOverrideDecodingRemainNatural() throws {
        let chinese = "微光照着回家的路。"
        let parsed = try XCTUnwrap(LyricsParser.lrc("[00:01.00]" + chinese + "\n[00:04.00]"))
        XCTAssertEqual(parsed.lines[0].text, chinese)
        let enhanced = try XCTUnwrap(LyricsParser.lrc("[00:01.00]<00:01.25>Small <00:02.00>lights!\n[00:03.00]"))
        XCTAssertEqual(enhanced.lines[0].text, "Small lights!")
        let oldData = Data(#"{"words":[{"text":"Morning","start":1,"end":2}],"start":1,"end":2}"#.utf8)
        let old = try JSONDecoder().decode(LyricLine.self, from: oldData)
        XCTAssertNil(old.originalText)
        XCTAssertEqual(old.text, "Morning")
    }

    func testPartialEnhancedLRCDoesNotClaimCompleteWordTiming() throws {
        let parsed = try XCTUnwrap(LyricsParser.lrc("[00:01.00]Morning <00:02.00>glow\n[00:04.00]"))
        XCTAssertFalse(parsed.isWordSynced)
        XCTAssertEqual(parsed.words.map(\.text), ["Morning", "glow"])
        XCTAssertEqual(parsed.lines[0].text, "Morning glow")
    }

    func testEnhancedLRCKeepsExplicitFinalWordEndBeforeInstrumentalGap() throws {
        let parsed = try XCTUnwrap(LyricsParser.lrc("[00:01.00]<00:01.00>Morning <00:02.00>glow<00:02.50>\n[00:09.00]"))
        XCTAssertTrue(parsed.isWordSynced)
        XCTAssertEqual(parsed.words[1].end, 2.5)
        XCTAssertEqual(parsed.lines[0].text, "Morning glow")
    }

    func testEnhancedNetEaseWordsCannotBeDowngradedByLRCLIBLines() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = LyricsFixtureProtocol.session(mode: .netEaseWords)
        defer { session.invalidateAndCancel() }
        let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"), session: session)
        let result = try await provider.lyrics(for: .init(title: "Signal", artist: "Paper Moon", duration: 10))
        XCTAssertTrue(result?.isWordSynced ?? false)
        XCTAssertTrue(result?.source.hasPrefix("NetEase") ?? false)
    }

    func testLRCLIBWordsBeatNetEaseEstimatedLines() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = LyricsFixtureProtocol.session(mode: .lrclibWords)
        defer { session.invalidateAndCancel() }
        let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"), session: session)
        let result = try await provider.lyrics(for: .init(title: "Signal", artist: "Paper Moon", duration: 10))
        XCTAssertTrue(result?.isWordSynced ?? false)
        XCTAssertTrue(result?.source.hasPrefix("LRCLIB") ?? false)
    }

    func testDiskCacheReusesCompatibleVideoLabelsWithoutNetwork() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = LyricsFixtureProtocol.session(mode: .estimated)
        defer { session.invalidateAndCancel() }
        let cache = directory.appendingPathComponent("Lyrics")
        let request = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", album: "First release", duration: 10, mediaID: "AbCdEfGhI05")
        let first = LyricsProvider(cacheDirectory: cache, session: session)
        XCTAssertNotNil(try await first.lyrics(for: request))
        let before = LyricsFixtureProtocol.requestCount()
        let restarted = LyricsProvider(cacheDirectory: cache, session: session)
        let updated = LyricsTrackRequest(title: "Signal (Official Audio)", artist: "Paper Moon - Topic", album: "Compilation", duration: 10, mediaID: "AbCdEfGhI05")
        XCTAssertNotNil(try await restarted.lyrics(for: updated))
        XCTAssertEqual(LyricsFixtureProtocol.requestCount(), before)
        let wrongEdition = LyricsTrackRequest(title: "Signal (DJ North Remix)", artist: "Paper Moon", duration: 10, mediaID: "AbCdEfGhI05")
        XCTAssertNil(try await restarted.lyrics(for: wrongEdition))
        XCTAssertTrue(LyricsFixtureProtocol.requestCount() > before)
    }
    func testAutomaticChecksRecordingMatchedWordsBeforePublishingNativeText() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"), session: LyricsFixtureProtocol.session(mode: .assistWrongWord))
        let request = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: 10, mediaID: "AbCdEfGhI09")
        let native = TimedLyrics(lines: [LyricLine(words: [], start: 0, end: 0, originalText: "Morning glow")], source: "YouTube Music · Source: Fixture", isWordSynced: false, isUntimed: true)
        let selected = try await provider.lyrics(for: request, nativeLyrics: native)
        XCTAssertTrue(selected?.isWordSynced == true)
        XCTAssertTrue(selected?.source.contains("catalog lyrics; YouTube Music text differs") == true)
        XCTAssertTrue(LyricsFixtureProtocol.requestCount() > 0)
        let assisted = try await provider.assistedNativeLyrics(for: request, nativeLyrics: native)
        XCTAssertNotNil(assisted)
        XCTAssertEqual(assisted?.words.map(\.text), ["Different", "words"])
        XCTAssertTrue(assisted?.source.hasPrefix("NetEase") == true)
        XCTAssertTrue(assisted?.source.contains("catalog lyrics; YouTube Music text differs") == true)
        XCTAssertTrue(assisted?.isWordSynced == true)
        XCTAssertEqual(native.lines.map(\.text), ["Morning glow"])
        let imported = try await provider.importLyrics(data: Data("[00:01.00]Original local import\n[00:04.00]".utf8), format: "lrc", for: request)
        let count = LyricsFixtureProtocol.requestCount()
        let result = try await provider.assistedNativeLyrics(for: request, nativeLyrics: native)
        XCTAssertEqual(result?.source, imported.source)
        XCTAssertEqual(LyricsFixtureProtocol.requestCount(), count)
    }

    func testNativeAssistRejectsWrongDurationCatalogButAllowsMatchingRecordingWords() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"), session: LyricsFixtureProtocol.session(mode: .assistWrongDuration))
        let request = LyricsTrackRequest(title: "Signal", artist: "Paper Moon", duration: 10, mediaID: "AbCdEfGhI10")
        let native = TimedLyrics(lines: [LyricLine(words: [], start: 0, end: 0, originalText: "Morning glow")], source: "YouTube Music", isWordSynced: false, isUntimed: true)
        let matched = try await provider.assistedNativeLyrics(for: request, nativeLyrics: native)
        XCTAssertTrue(matched?.isWordSynced == true)
        XCTAssertTrue(matched?.source.hasPrefix("NetEase") == true)
        XCTAssertTrue(matched?.source.contains("catalog lyrics; YouTube Music text differs") == true)
        // The fixture's NetEase recording is ten seconds; LRCLIB is twelve.
        // Isolating LRCLIB keeps duration rejection independent of text policy.
        let rejected = try await provider.preferredTimedLyrics(for: request, nativeLyrics: native, policy: .nativeAndLRCLIB)
        XCTAssertTrue(rejected?.isUntimed == true)
        XCTAssertEqual(rejected?.source, native.source)
        let automatic = try await provider.lyrics(for: request, nativeLyrics: native)
        XCTAssertTrue(automatic?.isWordSynced == true)
        XCTAssertTrue(automatic?.source.hasPrefix("NetEase") == true)
    }

    private func nativeFixture(_ lines: [String]) -> TimedLyrics {
        TimedLyrics(lines: lines.map { LyricLine(words: [], start: 0, end: 0, originalText: $0) },
                    source: "YouTube Music · Source: Fixture", isWordSynced: false, isUntimed: true)
    }
    private func wordFixture(_ lines: [[String]]) -> TimedLyrics {
        var ordinal = 0
        return TimedLyrics(lines: lines.map { pieces in
            let words = pieces.map { text in
                defer { ordinal += 1 }
                return LyricWord(text: text, start: Double(ordinal) + 1, end: Double(ordinal) + 1.4)
            }
            return LyricLine(words: words, start: words.first!.start, end: words.last!.end)
        }, source: "Original word fixture", isWordSynced: true)
    }
    func testNativeAssistIgnoresEditorialLineBreaksAndHeadersWithoutChangingCues() throws {
        let native = nativeFixture(["[Verse 1]", "Morning glow", "", "rises slowly", "[Chorus: Test singer]", "we go"])
        let catalog = wordFixture([["Morning", "glow", "rises", "slowly"], ["we", "go"]])
        let result = try XCTUnwrap(NativeLyricsTimingAssist.align(native: native, catalog: catalog, duration: 30, catalogDuration: 30))
        XCTAssertTrue(result.isWordSynced)
        XCTAssertEqual(result.lines.count, 3)
        XCTAssertEqual(result.lines.map(\.text).joined(separator: "\n"), native.lines.map(\.text).joined(separator: "\n"))
        XCTAssertEqual(result.words.map(\.start), catalog.words.map(\.start))
        XCTAssertEqual(result.words.map(\.end), catalog.words.map(\.end))
        XCTAssertFalse(result.words.contains { $0.start <= 2.7 && $0.end >= 2.7 })
        XCTAssertFalse(result.words.contains { $0.text.contains("Chorus") || $0.text.contains("Verse") })
        let mergedNative = nativeFixture(["Morning glow rises slowly we go"])
        let merged = try XCTUnwrap(NativeLyricsTimingAssist.align(native: mergedNative, catalog: catalog, duration: 30, catalogDuration: 30))
        XCTAssertEqual(merged.lines.count, 1)
        XCTAssertEqual(merged.words.map(\.start), catalog.words.map(\.start))
    }
    func testNativeAssistMapsCJKGroupingAndPunctuationWithoutRomanization() throws {
        let native = nativeFixture(["「青い風」Tokyo の朝", "君と走ろう！"])
        let catalog = wordFixture([["青", "い風Tokyo", "の", "朝君", "と走", "ろう"]])
        let result = try XCTUnwrap(NativeLyricsTimingAssist.align(native: native, catalog: catalog, duration: 30, catalogDuration: 30))
        XCTAssertEqual(result.lines.map(\.text).joined(separator: "\n"), native.lines.map(\.text).joined(separator: "\n"))
        XCTAssertEqual(result.words.map(\.start), catalog.words.map(\.start))
        XCTAssertEqual(result.words.map(\.end), catalog.words.map(\.end))
        XCTAssertTrue(result.words.contains { $0.text.contains("\n") })
        XCTAssertNil(NativeLyricsTimingAssist.align(native: native, catalog: wordFixture([["Aoi", "kaze", "Tokyo", "no", "asa", "kimi", "to", "hashirou"]]), duration: 30, catalogDuration: 30))
        XCTAssertNil(NativeLyricsTimingAssist.align(native: native, catalog: wordFixture([["赤い風Tokyoの朝君と走ろう"]]), duration: 30, catalogDuration: 30))
    }
    func testNativeAssistKeepsRepeatedVerseOrderAndRejectsDifferentWords() throws {
        let native = nativeFixture(["Again we rise", "Lanterns glow", "Again we rise"])
        let catalog = wordFixture([["Again", "we", "rise"], ["Lanterns", "glow"], ["Again", "we", "rise"]])
        let result = try XCTUnwrap(NativeLyricsTimingAssist.align(native: native, catalog: catalog, duration: 30, catalogDuration: 30))
        XCTAssertEqual(result.lines[2].words.first!.start, catalog.lines[2].start)
        for wrong in [wordFixture([["Again", "we", "rise"], ["Again", "we", "rise"], ["Lanterns", "glow"]]),
                      wordFixture([["Again", "we", "rise"], ["Lanterns", "glow"]]) ] {
            XCTAssertNil(NativeLyricsTimingAssist.align(native: native, catalog: wrong, duration: 30, catalogDuration: 30))
        }
        XCTAssertNil(NativeLyricsTimingAssist.align(native: nativeFixture(["the rapist"]), catalog: wordFixture([["therapist"]]), duration: 30, catalogDuration: 30))
        XCTAssertNil(NativeLyricsTimingAssist.align(native: nativeFixture(["café"]), catalog: wordFixture([["cafe"]]), duration: 30, catalogDuration: 30))
        XCTAssertNil(NativeLyricsTimingAssist.align(native: nativeFixture(["[Stay close]", "Morning glow"]), catalog: wordFixture([["Morning", "glow"]]), duration: 30, catalogDuration: 30))
    }
    func testCatalogAlternativeAllowsIsolatedTextEditsButRejectsChorusOrderAndWholeLineChanges() throws {
        var nativeWords = (0..<60).map { "marker\($0)" }
        var catalogWords = nativeWords; catalogWords[5] = "lantern"
        nativeWords[5] = "l*****"
        let native = nativeFixture(stride(from: 0, to: 60, by: 10).map { nativeWords[$0..<($0 + 10)].joined(separator: " ") })
        let catalog = wordFixture(stride(from: 0, to: 60, by: 10).map { Array(catalogWords[$0..<($0 + 10)]) })
        XCTAssertNil(NativeLyricsTimingAssist.align(native: native, catalog: catalog, duration: 100, catalogDuration: 100))
        let result = try XCTUnwrap(NativeLyricsTimingAssist.catalogAlternative(native: native, catalog: catalog, duration: 100, catalogDuration: 100))
        XCTAssertEqual(result.words, catalog.words)
        XCTAssertTrue(result.source.hasPrefix("Original word fixture"))
        XCTAssertTrue(result.source.contains("catalog lyrics; YouTube Music text differs"))
        XCTAssertTrue(result.isWordSynced)
        var swapped = nativeWords; swapped.swapAt(1, 2)
        XCTAssertNil(NativeLyricsTimingAssist.catalogAlternative(native: nativeFixture([swapped.joined(separator: " ")]), catalog: wordFixture([nativeWords]), duration: 100, catalogDuration: 100))
        XCTAssertNil(NativeLyricsTimingAssist.catalogAlternative(native: nativeFixture([nativeWords.joined(separator: " "), "marker0"]), catalog: wordFixture([nativeWords]), duration: 100, catalogDuration: 100))
        let isolatedLine = nativeFixture([nativeWords[..<5].joined(separator: " "), nativeWords[5], nativeWords[6...].joined(separator: " ")])
        XCTAssertNil(NativeLyricsTimingAssist.catalogAlternative(native: isolatedLine, catalog: catalog, duration: 100, catalogDuration: 100))
        XCTAssertNil(NativeLyricsTimingAssist.catalogAlternative(native: native, catalog: catalog, duration: 100, catalogDuration: 102))
        XCTAssertNil(LyricsMatch.score(request: .init(title: "Signal (Clean)", artist: "Paper Moon", duration: 100), title: "Signal (Explicit)", artist: "Paper Moon", duration: 100, maximumDurationDifference: 1))
    }
    func testCatalogAlternativeRejectsParsedCueBodyDisagreementAndOverlappingWindows() throws {
        let original = (0..<40).map { $0 == 10 ? "nativeonly" : "word\($0)" }
        let native = nativeFixture(stride(from: 0, to: 40, by: 10).map { original[$0..<($0 + 10)].joined(separator: " ") })
        for broken in ["word-order", "line-overlap", "word-overlap"] {
            let yrc = (0..<4).map { row -> String in
                let start = broken == "line-overlap" && row == 1 ? 5000 : row * 10000
                let words = (0..<10).map { column -> String in
                    let index = row * 10 + column, token = index == 10 ? "catalogonly" : "word\(index)"
                    let offset = broken == "word-order" && row == 0 ? (column == 1 ? 2 : column == 2 ? 1 : column) : column
                    let length = broken == "word-overlap" && column == 1 ? 1500 : 500
                    return "(\(start + offset * 1000),\(length),0)\(token) "
                }.joined()
                return "[\(start),10000]" + words
            }.joined(separator: "\n")
            if broken == "word-order" { XCTAssertNil(LyricsParser.yrc(yrc)); continue }
            let catalog = try XCTUnwrap(LyricsParser.yrc(yrc))
            XCTAssertTrue(LyricsTimingQuality.isUsable(catalog, duration: 100))
            XCTAssertNil(NativeLyricsTimingAssist.catalogAlternative(native: native, catalog: catalog, duration: 100, catalogDuration: 100))
            XCTAssertNil(NativeLyricsTimingAssist.align(native: nativeFixture(catalog.lines.map(\.text)), catalog: catalog, duration: 100, catalogDuration: 100))
        }
    }
    func testHighCoverageCatalogAlternativeHandlesRealRecordingCountPatternWithoutRetimingNative() throws {
        let catalogUnits = (0..<313).map { "unit\($0)" }
        var nativeUnits = catalogUnits; nativeUnits[5] = "nativeonly5"; nativeUnits[145] = "nativeonly145"
        nativeUnits.insert("additionalone", at: 30); nativeUnits.insert("additionaltwo", at: 201)
        var nativeLines = stride(from: 0, to: 315, by: 7).map { nativeUnits[$0..<($0 + 7)].joined(separator: " ") }
        nativeLines.insert("Oh, oh, oh", at: 20)
        for index in [5, 12, 19, 26, 33, 40].reversed() { nativeLines.insert("", at: index) }
        let native = nativeFixture(nativeLines)
        var pieces = stride(from: 0, to: 306, by: 6).map { start -> [String] in
            var words: [String] = []; var index = start
            while index < min(313, start + 6) {
                if index == 100 || index == 200 { words.append(catalogUnits[index] + "-" + catalogUnits[index + 1]); index += 2 }
                else { words.append(catalogUnits[index]); index += 1 }
            }
            return words
        }
        pieces.append(Array(catalogUnits[306..<313]))
        let original = wordFixture(pieces)
        let catalog = TimedLyrics(lines: original.lines.map { line in
            LyricLine(words: line.words.map { LyricWord(text: $0.text, start: $0.start * 0.5, end: $0.end * 0.5) }, start: line.start * 0.5, end: line.end * 0.5, originalText: line.text)
        }, source: "Original catalog fixture · estimated words", isWordSynced: false)
        XCTAssertEqual(native.lines.count, 52); XCTAssertEqual(catalog.lines.count, 52); XCTAssertEqual(catalog.words.count, 311)
        XCTAssertNil(NativeLyricsTimingAssist.align(native: native, catalog: catalog, duration: 245, catalogDuration: 244))
        let result = try XCTUnwrap(NativeLyricsTimingAssist.catalogAlternative(native: native, catalog: catalog, duration: 245, catalogDuration: 244))
        XCTAssertEqual(result.lines, catalog.lines)
        XCTAssertFalse(result.isWordSynced); XCTAssertFalse(result.isUntimed)
        XCTAssertTrue(result.source.contains("estimated words · catalog lyrics; YouTube Music text differs"))
        XCTAssertTrue(native.isUntimed); XCTAssertEqual(native.lines.map(\.text), nativeLines)
    }
    func testHighCoverageStillRejectsMissingRepeatedReorderedSubstantiveLinesAndWorkOverflow() throws {
        let base = (0..<300).map { "unit\($0)" }
        let lines = stride(from: 0, to: 300, by: 10).map { Array(base[$0..<($0 + 10)]) }
        let catalog = wordFixture(lines)
        var swappedWords = base; swappedWords.swapAt(17, 18)
        var swappedLines = lines; swappedLines.swapAt(3, 4)
        var shortLine = lines; shortLine.insert(["uniqueextra", "substantive"], at: 7)
        var repeatedLine = lines; repeatedLine.insert(Array(lines[7].prefix(2)), at: 7)
        var repeatedSuffix = lines; repeatedSuffix.insert(Array(lines[15].suffix(2)), at: 16)
        var twoAdlibs = lines; twoAdlibs.insert(["oh"], at: 5); twoAdlibs.insert(["ah"], at: 15)
        var hook = lines; hook.insert(["yeah", "yeah", "yeah"], at: 8)
        let invalid = [swappedLines, shortLine, repeatedLine, repeatedSuffix, twoAdlibs, hook]
        for text in invalid {
            XCTAssertNil(NativeLyricsTimingAssist.catalogAlternative(native: nativeFixture(text.map { $0.joined(separator: " ") }), catalog: catalog, duration: 400, catalogDuration: 400))
        }
        XCTAssertNil(NativeLyricsTimingAssist.catalogAlternative(native: nativeFixture(lines.map { $0.joined(separator: " ") }), catalog: wordFixture(repeatedSuffix), duration: 400, catalogDuration: 400))
        XCTAssertNil(NativeLyricsTimingAssist.catalogAlternative(native: nativeFixture([swappedWords.joined(separator: " ")]), catalog: wordFixture([base]), duration: 400, catalogDuration: 400))
        var missing = lines; missing.remove(at: 7)
        XCTAssertNil(NativeLyricsTimingAssist.catalogAlternative(native: nativeFixture(missing.map { $0.joined(separator: " ") }), catalog: catalog, duration: 400, catalogDuration: 400))
        let huge = (0..<6000).map { "unit\($0)" }
        let hugeLines = stride(from: 0, to: 6000, by: 100).map { Array(huge[$0..<($0 + 100)]) }
        var hugeNative = hugeLines; hugeNative[0][1] = "different"
        XCTAssertNil(NativeLyricsTimingAssist.catalogAlternative(native: nativeFixture(hugeNative.map { $0.joined(separator: " ") }), catalog: wordFixture(hugeLines), duration: 7000, catalogDuration: 7000))
    }
    func testNativeAssistContinuesPastFirstWrongTrueWordCandidateOnEachHost() async throws {
        for mode in [LyricsFixtureProtocol.Mode.assistNetEaseAlternative, .assistLRCLIBAlternative] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let session = LyricsFixtureProtocol.session(mode: mode)
            defer { session.invalidateAndCancel() }
            let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"), session: session)
            let native = nativeFixture(["Morning", "glow"])
            let result = try XCTUnwrap(try await provider.assistedNativeLyrics(for: .init(title: "Signal", artist: "Paper Moon", duration: 10), nativeLyrics: native))
            XCTAssertTrue(result.isWordSynced)
            XCTAssertEqual(result.lines.map(\.text), native.lines.map(\.text))
            XCTAssertTrue(result.source.contains(mode == .assistNetEaseAlternative ? "NetEase" : "LRCLIB"))
        }
    }
    func testRecordingMatchedCatalogWordsMayDifferFromUntimedNativeButRetainRecordingGuards() async throws {
        for mode in [LyricsFixtureProtocol.Mode.assistCatalogEdit, .assistCatalogDurationOne, .assistCatalogReordered, .assistCatalogGuest, .assistCatalogWrongEdition] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: directory) }
            let session = LyricsFixtureProtocol.session(mode: mode)
            defer { session.invalidateAndCancel() }
            let provider = LyricsProvider(cacheDirectory: directory.appendingPathComponent("Lyrics"), session: session)
            var words = (0..<60).map { "marker\($0)" }; words[5] = mode == .assistCatalogReordered ? "lantern" : "l*****"
            let native = nativeFixture([words.joined(separator: " ")])
            let result = try await provider.assistedNativeLyrics(for: .init(title: "Signal", artist: "Paper Moon", duration: 10), nativeLyrics: native)
            if mode == .assistCatalogEdit || mode == .assistCatalogDurationOne || mode == .assistCatalogReordered {
                XCTAssertNotNil(result); XCTAssertTrue(result?.isWordSynced == true)
                XCTAssertTrue(result?.source.hasPrefix("LRCLIB") == true)
                XCTAssertTrue(result?.source.contains("catalog lyrics; YouTube Music text differs") == true)
                XCTAssertTrue(result?.words.contains(where: { $0.text == "lantern" }) == true)
            } else { XCTAssertNil(result) }
            let automatic = try await provider.lyrics(for: .init(title: "Signal", artist: "Paper Moon", duration: 10), nativeLyrics: native)
            if let result { XCTAssertEqual(automatic?.lines, result.lines) }
            else { XCTAssertTrue(automatic?.isUntimed == true); XCTAssertEqual(automatic?.lines.map(\.text), native.lines.map(\.text)) }
        }
    }
}

private final class LyricsFixtureProtocol: URLProtocol, @unchecked Sendable {
    enum Mode: Sendable { case netEaseWords, lrclibWords, estimated, assistWrongWord, assistWrongDuration, assistNetEaseAlternative, assistLRCLIBAlternative, assistCatalogEdit, assistCatalogDurationOne, assistCatalogReordered, assistCatalogGuest, assistCatalogWrongEdition }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var mode = Mode.estimated
    nonisolated(unsafe) private static var count = 0
    nonisolated(unsafe) private static var wordRequests = 0

    static func session(mode: Mode) -> URLSession {
        lock.lock(); self.mode = mode; count = 0; wordRequests = 0; lock.unlock()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LyricsFixtureProtocol.self]
        return URLSession(configuration: configuration)
    }
    static func requestCount() -> Int { lock.lock(); defer { lock.unlock() }; return count }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); Self.count += 1; let mode = Self.mode
        if request.url?.host == "interface3.music.163.com" { Self.wordRequests += 1 }
        let wordRequest = Self.wordRequests; Self.lock.unlock()
        guard let url = request.url else { return }
        let enhanced = "[00:01.00]<00:01.00>Morning <00:02.00>glow\n[00:04.00]"
        let line = "[00:01.00]Morning glow\n[00:04.00]"
        var editWords = (0..<60).map { "marker\($0)" }; editWords[5] = "lantern"
        if mode == .assistCatalogReordered { editWords.swapAt(1, 2) }
        let edited = "[00:01.00]" + editWords.enumerated().map { String(format: "<00:%05.2f>", 1 + Double($0.offset) * 0.1) + $0.element + " " }.joined() + "<00:07.00>\n[00:08.00]"
        var status = 200
        let object: Any
        if url.host == "music.163.com" {
            var songs: [[String: Any]] = [.estimated, .assistLRCLIBAlternative, .assistCatalogEdit, .assistCatalogDurationOne, .assistCatalogReordered, .assistCatalogGuest, .assistCatalogWrongEdition].contains(mode) ? [] : [["id": 123, "name": "Signal", "artists": [["name": "Paper Moon"]], "duration": 10000]]
            if mode == .assistNetEaseAlternative { songs.append(["id": 124, "name": "Signal", "artists": [["name": "Paper Moon"]], "duration": 10000]) }
            object = ["result": ["songs": songs]]
        } else if url.host == "interface3.music.163.com" {
            object = ["lrc": ["lyric": mode == .assistWrongWord || mode == .assistWrongDuration || (mode == .assistNetEaseAlternative && wordRequest == 1) ? "[00:01.00]<00:01.00>Different <00:02.00>words\n[00:04.00]" : mode == .netEaseWords || mode == .assistNetEaseAlternative ? enhanced : line]]
        } else if url.host == "lrclib.net", url.path == "/api/get" {
            if mode == .assistNetEaseAlternative { status = 404; object = [:] }
            else { object = ["id": 456, "trackName": mode == .assistCatalogWrongEdition ? "Signal (Live)" : "Signal", "artistName": mode == .assistCatalogGuest ? "Other singer & Paper Moon" : "Paper Moon", "albumName": "First release", "duration": mode == .assistWrongDuration ? 12 : mode == .assistCatalogDurationOne ? 9 : 10,
                      "instrumental": false, "hasWordSync": false, "syncedLyrics": mode == .assistLRCLIBAlternative ? "[00:01.00]<00:01.00>Different <00:02.00>words\n[00:04.00]" : [.assistCatalogEdit, .assistCatalogDurationOne, .assistCatalogReordered, .assistCatalogGuest, .assistCatalogWrongEdition].contains(mode) ? edited : mode == .lrclibWords ? enhanced : line] }
        } else if url.host == "lrclib.net" {
            object = mode == .assistLRCLIBAlternative ? [["id": 457, "trackName": "Signal", "artistName": "Paper Moon", "duration": 10, "instrumental": false, "syncedLyrics": enhanced]] : []
        }
        else { status = 404; object = [:] }
        let data = try! JSONSerialization.data(withJSONObject: object)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() { }
}

@main
struct LyricsTestRunner {
    @MainActor
    static func main() async {
        let suite = LyricsTests()
        let tests: [(String, () throws -> Void)] = [
            ("YRC absolute timing and gaps", suite.testYRCKeepsAbsoluteMillisecondsAndWordGaps),
            ("YRC parentheses", suite.testYRCAllowsParenthesesInActualWords),
            ("YRC malformed intervals", suite.testYRCRejectsInvalidAndOutOfLineWordTiming),
            ("LRC repeated timestamps", suite.testLRCRepeatsLinesAndUsesBlankTimestampAsBoundary),
            ("LRC offset and precision", suite.testLRCOffsetPositiveDisplaysEarlierAndKeepsMilliseconds),
            ("Enhanced LRC leading gap", suite.testEnhancedLRCPreservesDelayBeforeFirstWord),
            ("Enhanced LRC repeated lines", suite.testEnhancedLRCRepeatedLineMovesWordTimesByLineDifference),
            ("LRC malformed input", suite.testMalformedLRCDoesNotCreateInventedLyrics),
            ("Lyricsfile actual word intervals", suite.testLyricsfileRealWordsAndInferredMissingEnd),
            ("Lyricsfile unindented YAML", suite.testLyricsfileAcceptsSerdeYAMLUnindentedSequences),
            ("Lyricsfile unsupported/missing data", suite.testLyricsfileRejectsAliasesAndMissingWordStarts),
            ("Wrong-recording rejection", suite.testMatchingRejectsWrongSongArtistAndDuration),
            ("YouTube labels and versions", suite.testMatchingNormalizesYouTubeLabelsButPreservesVersions),
            ("Duration candidate ranking", suite.testDurationAgreementRanksExactRecordingHigher),
            ("Long-title edition rejection", suite.testLongTitlesCannotHideWrongEdition),
            ("Named remix matching", suite.testRemixerIdentityAndDelimiterNormalization),
            ("Speed edition isolation", suite.testSpeedVariantSynonymsKeepTheirOwnTimeline),
            ("Featured artists and title prefixes", suite.testFeaturedCreditsAndKnownArtistPrefix),
            ("Edition in single metadata", suite.testVersionOnlyInSingleAlbumName),
            ("Verified video title parsing", suite.testVideoMetadataAlternateKeepsBaseAndActualEdition),
            ("Video edit duration gate", suite.testVideoAlternateDurationRequiresNearExactRecording),
            ("Timestamp quality", suite.testTimingQualityRejectsWrongTimelineAndPreservesGaps),
            ("Line-only Lyricsfile", suite.testLineOnlyLyricsfileMarkedEstimated),
            ("Unicode estimated tokens", suite.testEstimatedTokenBoundariesPreserveLanguageAndPunctuation),
            ("Punctuation timing weight", suite.testEstimatedPunctuationDoesNotConsumeSungWordTime),
            ("Source candidate quality", suite.testCandidateWinnerPrioritizesTrueTimingThenRecordingMatch),
            ("Guarded video cache identity", suite.testStableVideoCacheIdentityRejectsEditionCoverAndDurationChanges),
            ("Stable playback labels", suite.testPlaybackIdentityKeepsHarmlessLabelsAndDurationStable),
            ("Playback edition and performer identity", suite.testPlaybackIdentityDistinguishesNamedEditionsAndPerformers),
            ("Playback album/video identity", suite.testPlaybackIdentityUsesAlbumEditionAndVideoID),
            ("Natural source line and old override", suite.testSourceLineTextAndOldOverrideDecodingRemainNatural),
            ("Partial enhanced timing fallback", suite.testPartialEnhancedLRCDoesNotClaimCompleteWordTiming),
            ("Explicit Enhanced-LRC ending", suite.testEnhancedLRCKeepsExplicitFinalWordEndBeforeInstrumentalGap),
            ("Native editorial line/header alignment and cue gaps", suite.testNativeAssistIgnoresEditorialLineBreaksAndHeadersWithoutChangingCues),
            ("Native CJK grouping and script preservation", suite.testNativeAssistMapsCJKGroupingAndPunctuationWithoutRomanization),
            ("Native full repeated-section chronology", suite.testNativeAssistKeepsRepeatedVerseOrderAndRejectsDifferentWords),
            ("Attributed catalog edit fallback and structural rejection", suite.testCatalogAlternativeAllowsIsolatedTextEditsButRejectsChorusOrderAndWholeLineChanges),
            ("Catalog alternative rejects malformed parsed cue chronology", suite.testCatalogAlternativeRejectsParsedCueBodyDisagreementAndOverlappingWindows),
            ("High-coverage catalog fallback with recording count pattern", suite.testHighCoverageCatalogAlternativeHandlesRealRecordingCountPatternWithoutRetimingNative),
            ("High coverage still rejects structural edits and oversized work", suite.testHighCoverageStillRejectsMissingRepeatedReorderedSubstantiveLinesAndWorkOverflow),
        ]
        for (name, body) in tests {
            let before = Checks.failures
            do { try body() }
            catch { Checks.fail("\(name): \(error)", file: #fileID, line: #line) }
            if Checks.failures == before { print("PASS \(name)") }
        }
        let asyncTests: [(String, () async throws -> Void)] = [
            ("Imported YRC persistence and priority", suite.testImportedYRCOverridesAndPersistsAcrossMetadataChange),
            ("Invalid import and override removal", suite.testInvalidImportPreservesExistingAndRemovalClearsOverride),
            ("Named remix override isolation", suite.testMetadataOverridesKeepNamedRemixesSeparate),
            ("NetEase Enhanced-LRC priority", suite.testEnhancedNetEaseWordsCannotBeDowngradedByLRCLIBLines),
            ("LRCLIB word priority", suite.testLRCLIBWordsBeatNetEaseEstimatedLines),
            ("Stable disk cache and edition guard", suite.testDiskCacheReusesCompatibleVideoLabelsWithoutNetwork),
            ("Automatic exact words precede attributed native-text fallback", suite.testAutomaticChecksRecordingMatchedWordsBeforePublishingNativeText),
            ("Native assist keeps recording-duration rejection independent of text", suite.testNativeAssistRejectsWrongDurationCatalogButAllowsMatchingRecordingWords),
            ("Native assist checks later true-word candidate per host", suite.testNativeAssistContinuesPastFirstWrongTrueWordCandidateOnEachHost),
            ("Catalog word preference over untimed text retains recording guards", suite.testRecordingMatchedCatalogWordsMayDifferFromUntimedNativeButRetainRecordingGuards),
        ]
        for (name, body) in asyncTests {
            let before = Checks.failures
            do { try await body() }
            catch { Checks.fail("\(name): \(error)", file: #fileID, line: #line) }
            if Checks.failures == before { print("PASS \(name)") }
        }
        print("\(tests.count + asyncTests.count) tests, \(Checks.failures) failures")
        if Checks.failures > 0 { exit(1) }
    }
}
