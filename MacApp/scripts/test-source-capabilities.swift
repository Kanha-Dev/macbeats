import Foundation

@main struct SourceCapabilityTests {
    static func main() throws {
        var assertions = 0
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            precondition(condition(), message); assertions += 1
        }
        let strict = Set(LyricSourcePolicy.allCases.filter { $0.timingCapability == .trueWordsOnly })
        require(strict == Set([.trueWordOnly, .netEaseWords, .lrclibWords, .communityTTMLWords, .betterLyricsTTMLWords, .qqWords]), "Every catalog has a strict source-word configuration")
        require(strict == Set(LyricSourcePolicy.allCases.filter(\.requiresWordTiming)), "Capability must follow the production strict-word gate")
        require(LyricSourcePolicy.nativeYouTube.timingCapability == .nativeLinesOrUntimed, "The current native bridge receives lines/plain text, not word records")
        require(LyricSourcePolicy.nativeYouTube.detail.contains("estimated words") && LyricSourcePolicy.nativeYouTube.detail.contains("untimed"), "Native fallback must distinguish derived estimates from untimed text")
        require(LyricSourcePolicy.communityTTML.timingCapability == .trueWordsOrEstimates, "TTML can contain only line clocks")
        require(LyricSourcePolicy.qqWordTiming.timingCapability == .trueWordsOrEstimates, "A QRC chunk can contain a full phrase")
        require(LyricSourcePolicy.qqWordTiming.detail.contains("unverified"), "Explicit QQ recording uncertainty stays visible")
        for policy in LyricSourcePolicy.allCases {
            if policy.requiresWordTiming {
                require(policy.menuTitle == (policy == .trueWordOnly ? "2. " : "") + policy.title, "Strict title already states its capability and must not repeat it: \(policy)")
            } else {
                require(policy.menuTitle.contains(policy.timingCapability.menuLabel), "Non-strict menu/accessibility labels include timing capability: \(policy)")
            }
            require(!policy.summary.isEmpty && !policy.timingCapability.label.isEmpty, "Every source choice retains a concise summary and accessible capability")
        }
        require(LyricSourcePolicy.bestAutomatic.menuTitle.contains("Recommended"), "Recommendation survives the capability suffix")
        require(LyricSourcePolicy.preferenceGroups[0].policies.compactMap(\.recommendationRank) == [1, 2], "Automatic words-first and strict words lead the recommendations")
        require(LyricSourcePolicy.preferenceGroups[1].policies.allSatisfy(\.requiresWordTiming), "Individual source-word choices precede estimated fallbacks")
        require(LyricSourcePolicy.preferenceGroups[1].policies == [.netEaseWords, .communityTTMLWords, .lrclibWords, .betterLyricsTTMLWords, .qqWords],
                "Strict provider choices follow Automatic's published catalog ranking")
        require(LyricCatalogSource.displayedProviders.filter { LyricSourcePolicy.automaticExactOrder.contains($0) } == LyricSourcePolicy.automaticExactOrder,
                "Observed provider rows follow the same catalog ranking as Automatic")
        require(LyricSourcePolicy.preferenceGroups[2].policies.allSatisfy { !$0.requiresWordTiming }, "Estimated fallback choices have a separate group")
        require(!LyricSourcePolicy.preferenceGroups[2].policies.contains(.nativeYouTube) && LyricSourcePolicy.preferenceGroups.last?.policies == [.nativeYouTube],
                "Native line/text choice is separate and last, after every estimated catalog choice")
        require(LyricSourcePolicy.qqWords.detail.contains("Unverified") && LyricSourcePolicy.qqWords.checkedCatalogProviders.contains(.lrclib), "Strict QQ requires independent recording proof")
        require([LyricSourcePolicy.netEase, .lrclib, .communityTTML, .betterLyricsTTML, .qqWordTiming].allSatisfy { $0.title.contains("with estimates") }, "Fallback-capable catalog names make estimates explicit")
        let explanation = LyricSourcePolicy.automaticSelectionSteps.map { $0.title + " " + $0.detail }.joined(separator: " ")
        require(LyricSourcePolicy.nativeYouTube.summary.contains("line timing") && LyricSourcePolicy.nativeYouTube.summary.contains("lyrics text") && LyricSourcePolicy.nativeYouTube.summary.contains("estimated"), "Native choice reflects line/text ingress and derived estimates")
        require(!explanation.contains("YouTube Music’s actual word cues"), "Automatic explanation must not promise unsupported native word ingress")
        require(LyricSourcePolicy.preferenceGroups[0].policies.map(\.title) == ["Automatic", "Exact words only"], "The default page has two clear primary choices")
        require([LyricObservedTiming.sourceWords, .estimated, .line, .untimed].map(\.label) == ["Exact word by word sync", "Estimated word by word sync", "Line by line sync", "Only lyrics text"], "The four main labels follow the user terminology")
        require(LyricObservedTiming.mixed.label == LyricObservedTiming.estimated.label, "Mixed timing must never use the exact label")

        let yrc = LyricsParser.yrc("[1000,3000](1000,1000,0)Small (2000,1000,0)bright (3000,1000,0)lights")!
        let phraseYRC = LyricsParser.yrc("[1000,3000](1000,3000,0)Small bright lights")!
        let enhancedLRC = LyricsParser.lrc("[00:01.00]<00:01.00>Small <00:02.00>bright <00:03.00>lights<00:04.00>", duration: 4)!
        let lineLRC = LyricsParser.lrc("[00:01.00]Small bright lights", duration: 4)!
        let wordTTML = TTMLLyricsParser.parse("<tt><body><p begin=\"1s\" end=\"4s\"><span begin=\"1s\" end=\"2s\">Small </span><span begin=\"2s\" end=\"3s\">bright </span><span begin=\"3s\" end=\"4s\">lights</span></p></body></tt>")!.lyrics
        let lineTTML = TTMLLyricsParser.parse("<tt><body><p begin=\"1s\" end=\"4s\">Small bright lights</p></body></tt>")!.lyrics
        func qrc(_ text: String) -> TimedLyrics {
            QRCLyricsParser.parse("<QrcInfos><LyricInfo><Lyric_1 LyricContent=\"\(text)\"/></LyricInfo></QrcInfos>")!.lyrics
        }
        let wordQRC = qrc("[1000,3000]Small (1000,1000)bright (2000,1000)lights(3000,1000)")
        let phraseQRC = qrc("[1000,3000]Small bright lights(1000,3000)")
        let fixtures: [(String, TimedLyrics, Bool)] = [
            ("NetEase YRC word cues", yrc, true), ("NetEase YRC phrase cues", phraseYRC, false),
            ("Enhanced LRC word cues", enhancedLRC, true), ("Ordinary LRC line cues", lineLRC, false),
            ("AMLL TTML word spans", wordTTML, true), ("AMLL TTML line-only", lineTTML, false),
            ("QQ QRC word chunks", wordQRC, true), ("QQ QRC phrase chunk", phraseQRC, false)
        ]
        for (name, lyrics, actualWords) in fixtures {
            require(lyrics.isWordSynced == actualWords, "Capability label must cover actual parser behavior: \(name)")
        }
        let directory = URL(fileURLWithPath: "build/source-capabilities")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let report: [String: Any] = ["assertions": assertions, "policies": LyricSourcePolicy.allCases.map { policy in
            ["id": policy.rawValue, "menuTitle": policy.menuTitle, "capability": policy.timingCapability.label, "strictWordTiming": policy.requiresWordTiming] as [String: Any]
        }, "parserFixtures": fixtures.map { ["format": $0.0, "actualWordTiming": $0.1.isWordSynced] as [String: Any] },
        "scope": "Presentation metadata checked against production strict policy gates and original word/line/phrase parser fixtures. This does not measure source availability or sung-word audio accuracy."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("metadata.json"))
        print("PASS \(assertions) timing-capability assertions; all\(LyricSourcePolicy.allCases.count) source labels and8 format fixtures")
    }
}
