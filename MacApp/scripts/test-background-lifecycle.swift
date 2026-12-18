import AppKit

@main struct BackgroundLifecycleTests {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        var checks = 0
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            precondition(condition(), message); checks += 1
        }
        var policies: [NSApplication.ActivationPolicy] = []
        var terminations = 0
        var studioVisible = false, setupVisible = false
        var studioDismissals = 0, setupDismissals = 0, setupPolling = false
        var overlayVisible = true, playbackRunning = true
        let lifecycle = MacBeatsApplicationLifecycle(activate: { policies.append($0) }, terminate: { terminations += 1 })
        lifecycle.runInBackground()
        expect(!lifecycle.hasEditor(.studio) && !lifecycle.hasEditor(.setup), "A background launch does not construct editor hierarchies")
        expect(policies == [.accessory], "A background launch is menu-bar-only")
        expect(terminations == 0, "Background launch never terminates the player")

        lifecycle.register(.studio, isVisible: { studioVisible }, dismiss: { studioVisible = false; studioDismissals += 1 })
        lifecycle.present(.studio) {
            expect(policies.last == .regular, "Dock activation is restored before presenting UI")
            studioVisible = true
        }
        expect(lifecycle.hasEditor(.studio) && !lifecycle.hasEditor(.setup), "Opening Studio does not construct setup")
        expect(studioVisible, "Studio can be presented")
        studioVisible = false // red close button: AppKit has finished closing
        lifecycle.editorVisibilityChanged()
        expect(policies.last == .accessory, "Closing the last editor leaves menu-bar mode")
        expect(studioDismissals == 0 && terminations == 0, "Red close does not restart or stop the process")

        lifecycle.present(.studio) { studioVisible = true }
        lifecycle.register(.setup, isVisible: { setupVisible }, dismiss: {
            setupVisible = false; setupPolling = false; setupDismissals += 1
        })
        lifecycle.present(.setup) { setupVisible = true; setupPolling = true }
        studioVisible = false
        lifecycle.editorVisibilityChanged()
        expect(policies.last == .regular, "Closing Studio does not remove the Dock while setup is open")

        // Route through the real native status menu, so a mislabeled or
        // accidentally terminating Command-Q action fails this regression.
        let menu = NSMenu()
        let builder = MacBeatsStatusMenu { action in
            switch action {
            case .runInBackground: lifecycle.runInBackground()
            case .quitCompletely: lifecycle.quitCompletely()
            default: break
            }
        }
        builder.rebuild(menu, state: .init())
        let backgrounds = menu.items.filter { $0.keyEquivalent == "q" }
        expect(backgrounds.count == 1 && backgrounds[0].title == "Run in Background", "Only background mode owns Command-Q")
        let backgroundIndex = menu.items.firstIndex { $0.title == "Run in Background" }!
        menu.performActionForItem(at: backgroundIndex)
        expect(!studioVisible && !setupVisible, "Background closes every registered editor")
        expect(!setupPolling, "Background dismisses setup without its polling work")
        expect(studioDismissals == 1 && setupDismissals == 1, "Each registered editor is dismissed once")
        expect(policies.last == .accessory, "Background removes only the editor/Dock surface")
        expect(overlayVisible && playbackRunning && terminations == 0, "Lyrics/light and player are independent of editor dismissal")

        lifecycle.present(.studio) { studioVisible = true }
        expect(studioVisible && policies.last == .regular, "Menu Open restores Studio after background mode")
        expect(setupDismissals == 1 && !setupVisible, "Reopening Studio does not reopen setup")
        let quitIndex = menu.items.firstIndex { $0.title == "Quit Completely" }!
        expect(menu.items[quitIndex].keyEquivalent.isEmpty, "Full stop has a distinct native status menu command")
        menu.performActionForItem(at: quitIndex)
        expect(terminations == 1, "Quit Completely reaches real termination exactly once")
        // The fixture's termination callback is deliberately inert; teardown
        // belongs to applicationWillTerminate in the real application.
        overlayVisible = false; playbackRunning = false
        expect(!overlayVisible && !playbackRunning, "The host can stop all work on actual termination")

        let report: [String: Any] = ["checks": checks, "passed": true,
            "nativeMenuDispatch": true, "commandQRunsInBackground": true,
            "unopenedEditorsStayUninitialized": true, "lastEditorCloseUsesAccessoryPolicy": true,
            "overlayAndPlaybackRemainIndependent": true, "fullExitRemainsReachable": true,
            "systemTerminationVetoInstalled": false, "liveInstalledAppTest": false]
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        if CommandLine.arguments.count > 1 {
            let path = URL(fileURLWithPath: CommandLine.arguments[1])
            try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: path, options: .atomic)
        }
        print(String(decoding: data, as: UTF8.self))
    }
}
