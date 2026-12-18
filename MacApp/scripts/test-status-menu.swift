import AppKit

@main struct StatusMenuTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        var dispatched: [MacBeatsMenuAction] = []
        let builder = MacBeatsStatusMenu { dispatched.append($0) }
        let menu = NSMenu()
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { fatalError(message) }
        }
        func find(_ path: [String], in current: NSMenu? = nil) -> NSMenuItem {
            let current = current ?? menu
            guard let head = path.first, let item = current.items.first(where: { $0.title == head }) else { fatalError("Missing menu path: \(path)") }
            if path.count == 1 { return item }
            guard let child = item.submenu else { fatalError("Missing submenu: \(path)") }
            return find(Array(path.dropFirst()), in: child)
        }
        func validateTree(_ current: NSMenu, depth: Int = 0) -> (leaves: Int, maxDepth: Int) {
            expect(!current.autoenablesItems, "AppKit must not override explicit enabled states")
            expect(current.items.first?.isSeparatorItem != true && current.items.last?.isSeparatorItem != true, "No empty edge separators")
            var leaves = 0, maxDepth = depth, previousSeparator = false
            for item in current.items {
                expect(!(previousSeparator && item.isSeparatorItem), "No adjacent separators")
                previousSeparator = item.isSeparatorItem
                if let submenu = item.submenu {
                    expect(item.target !== builder && item.representedObject == nil, "Navigation groups must not dispatch settings")
                    let children = validateTree(submenu, depth: depth + 1)
                    leaves += children.leaves; maxDepth = max(maxDepth, children.maxDepth)
                } else if let action = item.action {
                    expect(item.target === builder, "Every status action must have its retained target")
                    expect(item.target?.responds(to: action) == true, "Every selector must be implemented")
                    leaves += 1
                } else if !item.isSeparatorItem {
                    expect(!item.isEnabled, "Information rows must be disabled")
                }
            }
            return (leaves, maxDepth)
        }
        func invokeAll(_ current: NSMenu) {
            for (index, item) in current.items.enumerated() {
                if let submenu = item.submenu { invokeAll(submenu) }
                else if item.action != nil && item.isEnabled { current.performActionForItem(at: index) }
            }
        }

        builder.rebuild(menu, state: MacBeatsMenuState())
        expect(!menu.items.contains(where:{$0.title == "Exit All Lyric Modes"}), "Inactive fullscreen sessions add no menu clutter")
        expect(!find(["Playback", "Play"]).isEnabled, "Disconnected Play is disabled")
        expect(!find(["Playback", "Previous"]).isEnabled, "Disconnected skip is disabled")
        expect(find(["Playback", "Open Music App"]).isEnabled, "Opening the selected music app always works")
        expect(!find(["Lyrics", "Try Again"]).isEnabled, "Retry requires a track")
        expect(!find(["Lyrics", "Import Lyrics…"]).isEnabled, "Import requires a recording")
        expect(!find(["Lyrics", "Timing", "Reset Timing"]).isEnabled, "Zero timing reset is disabled")
        expect(find(["Lyrics", "Source & Sync…"]).isEnabled, "Source settings work without playback")
        let disconnectedActions = dispatched.count
        let disabledPlay = find(["Playback", "Play"])
        _ = NSApp.sendAction(disabledPlay.action!, to: disabledPlay.target, from: disabledPlay)
        expect(dispatched.count == disconnectedActions, "Disabled actions are guarded at the dispatch boundary")

        var state = MacBeatsMenuState(trackTitle: String(repeating: "Long song 👩🏽‍🚀 ", count: 20), timingDescription: String(repeating: "Word timing ", count: 20), sourceTitle: "Best available · Recommended", isConnected: true, isPaused: false,
                                      desktopLyrics: true, desktopAlbumColors: false, lockLyrics: true, lockControlsHidden: false, lockControlsCollapsed: true, lighting: true, trackTimingOffset: 0.2, activeLyricModeDisplayCount: 2)
        builder.rebuild(menu, state: state)
        let tree = validateTree(menu)
        expect(tree.maxDepth == 2, "At most two nested layers below the root")
        expect(menu.items.count == 12, "Active fullscreen scenes add one concise exit action")
        expect(menu.items[0].title.count <= 58 && menu.items[0].toolTip == state.trackTitle.trimmingCharacters(in: .whitespaces), "Long song status retains full accessible detail")
        expect(menu.items[1].title.count <= 76, "Source description cannot create a huge menu")
        expect(find(["Playback", "Pause"]).isEnabled, "Connected playing state offers Pause")
        expect(find(["Appearance", "Desktop", "Show Lyrics"]).state == .on, "Desktop toggle reflects preferences")
        expect(find(["Appearance", "Desktop", "Album Colors"]).state == .off, "Album colors reflect preferences")
        expect(find(["Appearance", "Lock Screen", "Show Controls"]).state == .on, "Visible control state is correct")
        expect(find(["Appearance", "Lock Screen", "Compact Controls"]).state == .on, "Compact state is correct")
        expect(find(["Appearance", "Lights", "Show Lights"]).state == .on, "Light enabled state is correct")
        expect(find(["Lyrics", "Source & Sync…"]).toolTip == "Current preference: Best available · Recommended", "Source shortcut explains the active preference")
        expect(find(["Settings", "All Settings…"]).keyEquivalent == ",", "Settings keyboard shortcut is present")
        expect(find(["Run in Background"]).keyEquivalent == "q", "Command-Q enters background mode")
        expect(find(["Quit Completely"]).keyEquivalent.isEmpty, "Full stop cannot accidentally take the regular Command-Q shortcut")
        invokeAll(menu)
        expect(Set(dispatched) == Set(MacBeatsMenuAction.allCases), "Every declared feature dispatches through a real NSMenu target")
        expect(dispatched.count == MacBeatsMenuAction.allCases.count, "Each menu action has one discoverable home")

        state.isPaused = true; state.lockControlsHidden = true; state.trackTimingOffset = 0
        builder.rebuild(menu, state: state)
        expect(find(["Playback", "Play"]).isEnabled, "Paused source offers Play")
        expect(find(["Appearance", "Lock Screen", "Show Controls"]).state == .off, "Hidden controls have an unchecked visible toggle")
        expect(!find(["Appearance", "Lock Screen", "Compact Controls"]).isEnabled, "Hidden controls cannot change invisible compact state")
        expect(!find(["Lyrics", "Timing", "Reset Timing"]).isEnabled, "Reset disables after timing is cleared")
        expect(validateTree(menu).leaves == tree.leaves, "Repeated opening does not duplicate menu items")

        // AppKit widths, rather than character counts, are the regression: a
        // joined emoji or CJK glyph can occupy far more space than a Latin one.
        let fixtures: [(String, String, String)] = [
            ("latin", String(repeating: "WideWWW song title ", count: 40), String(repeating: "NetEase · word timing · catalog lyrics; YouTube Music text differs ", count: 10)),
            ("cjk", String(repeating: "日本語歌詞中文音楽", count: 40), String(repeating: "YouTube Music · 日本語時間情報と歌詞 ", count: 20)),
            ("emoji", String(repeating: "👩🏽‍🚀🎼🕷️🌟 ", count: 50), String(repeating: "👩🏽‍🚀 Source word timing · LyricFind · ", count: 30)),
            ("combining", String(repeating: "a\u{301} 🇯🇵 👨‍👩‍👧‍👦 ", count: 80), String(repeating: "Source: Musixmatch · fallback timing · ", count: 30))
        ]
        let fullSource = String(repeating: "Native + NetEase + LRCLIB + TTML source preference ", count: 60)
        var measuredWidths: [[String: Any]] = []
        func maximumMenuWidth(_ current: NSMenu) -> CGFloat {
            current.items.compactMap(\.submenu).reduce(current.size.width) { max($0, maximumMenuWidth($1)) }
        }
        for (name, title, timing) in fixtures {
            state.trackTitle = title; state.timingDescription = timing; state.sourceTitle = fullSource
            state.trackTimingOffset = .greatestFiniteMagnitude
            builder.rebuild(menu, state: state)
            let font = menu.font ?? NSFont.menuFont(ofSize: 0)
            let widths = menu.items.prefix(2).map { ($0.title as NSString).size(withAttributes: [.font: font]).width }
            expect(widths.allSatisfy { $0 <= MacBeatsStatusMenu.maximumStatusTextWidth + 0.01 }, "Status labels must fit the measured text budget: \(name)")
            expect(menu.items[0].toolTip == title.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "), "Full Unicode title stays in the tooltip")
            expect(menu.items[1].toolTip == timing.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "), "Full provider detail stays in the tooltip")
            expect(find(["Lyrics", "Source & Sync…"]).toolTip == "Current preference: \(fullSource)", "Long preference stays in a tooltip, never a width-driving row")
            let rootWidth = menu.size.width, maximumWidth = maximumMenuWidth(menu)
            expect(rootWidth <= 300 && maximumWidth <= 300, "Native menu width must stay compact, including extreme timing offsets: \(name), \(maximumWidth)")
            expect(validateTree(menu).leaves == tree.leaves, "Width changes preserve all actions")
            measuredWidths.append(["fixture": name, "rootWidthPoints": rootWidth, "maximumTreeWidthPoints": maximumWidth,
                "titleTextWidthPoints": widths[0], "timingTextWidthPoints": widths[1]])
        }
        state.trackTitle = "Song"; state.timingDescription = "Source word timing"; state.trackTimingOffset = 0
        builder.rebuild(menu, state: state)
        expect(menu.size.width <= 300, "Reopening after long metadata does not retain a huge width")

        let report: [String: Any] = ["passed": true, "rootRows": menu.items.count, "actionCount": tree.leaves, "maximumSubmenuDepth": tree.maxDepth,
                                  "nativeTargetDispatch": true, "disabledDispatchGuard": true, "checkedStates": true, "pausedAndDisconnectedStates": true,
                                  "productionPreferencesChanged": false, "actualStatusItemClickTest": false,
                                  "statusTextWidthBudgetPoints": MacBeatsStatusMenu.maximumStatusTextWidth,
                                  "unicodeWidthMeasurements": measuredWidths, "reopenAfterLongMetadataWidthPoints": menu.size.width]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        if CommandLine.arguments.count > 1 {
            let destination = URL(fileURLWithPath: CommandLine.arguments[1])
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
        }
        print(String(data: data, encoding: .utf8)!)
    }
}
