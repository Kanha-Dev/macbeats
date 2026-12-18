import Foundation

@main struct MusicSetupInstallerTests {
    static func main() throws {
        let fm = FileManager.default
        let temporary = fm.temporaryDirectory.appendingPathComponent("Mac Beats setup \(UUID().uuidString)")
        defer { try? fm.removeItem(at: temporary) }
        let home = temporary.appendingPathComponent("Test Home")
        let bundle = temporary.appendingPathComponent("Mac Beats.app")
        let resources = bundle.appendingPathComponent("Contents/Resources/ChromeExtension")
        let binary = bundle.appendingPathComponent("Contents/MacOS/VerciBridge")
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        try fm.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("fixture executable".utf8).write(to: binary)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        for name in MacBeatsChromeSetup.runtimeFiles {
            try fm.copyItem(at: URL(fileURLWithPath: "Extension").appendingPathComponent(name), to: resources.appendingPathComponent(name))
        }
        var checks = 0
        func expect(_ condition: @autoclosure () -> Bool, _ note: String) {
            precondition(condition(), note); checks += 1
        }
        let destination = try MacBeatsChromeSetup.prepare(bundle: bundle, home: home)
        expect(destination.standardizedFileURL.path == MacBeatsChromeSetup.extensionFolder(home: home).standardizedFileURL.path, "Stable extension path retains Chrome ID")
        for name in MacBeatsChromeSetup.runtimeFiles {
            let expected = try Data(contentsOf: resources.appendingPathComponent(name))
            let observed = try Data(contentsOf: destination.appendingPathComponent(name))
            expect(expected == observed, "Each runtime asset copied without alteration: \(name)")
        }
        let hostURL = home.appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts/\(MacBeatsChromeSetup.hostName).json")
        let host = try JSONSerialization.jsonObject(with: Data(contentsOf: hostURL)) as! [String: Any]
        expect(host["path"] as? String == binary.path, "Host resolves spaces and current app path")
        expect(host["allowed_origins"] as? [String] == ["chrome-extension://\(MacBeatsChromeSetup.extensionID)/"], "Only existing extension origin allowed")
        let unrelated = destination.appendingPathComponent("local-notes.txt")
        try Data("Keep me".utf8).write(to: unrelated)
        try MacBeatsChromeSetup.prepare(bundle: bundle, home: home)
        expect(fm.fileExists(atPath: unrelated.path), "Repeat repair preserves unrelated user files")
        var manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: resources.appendingPathComponent("manifest.json"))) as! [String: Any]
        let validManifest = manifest
        for hosts in [
            ["https://music.youtube.com/*"],
            ["https://music.youtube.com/*", "https://open.spotify.com/*", "https://music.apple.com/*", "https://example.com/*"],
            ["https://music.youtube.com/*", "https://open.spotify.com/*", "https://music.apple.com/*", "https://music.apple.com/*"]
        ] {
            manifest = validManifest; manifest["host_permissions"] = hosts
            try JSONSerialization.data(withJSONObject: manifest).write(to: resources.appendingPathComponent("manifest.json"))
            do { try MacBeatsChromeSetup.prepare(bundle: bundle, home: home); preconditionFailure("Incomplete, broader or duplicate grants must be rejected") }
            catch MacBeatsChromeSetup.SetupError.invalidExtension { checks += 1 }
        }
        manifest = validManifest
        manifest["permissions"] = ["nativeMessaging", "tabs"]
        try JSONSerialization.data(withJSONObject: manifest).write(to: resources.appendingPathComponent("manifest.json"))
        do { try MacBeatsChromeSetup.prepare(bundle: bundle, home: home); preconditionFailure("Broader permissions must be rejected") }
        catch MacBeatsChromeSetup.SetupError.invalidExtension { checks += 1 }
        try fm.removeItem(at: resources.appendingPathComponent("manifest.json"))
        try fm.copyItem(at: URL(fileURLWithPath: "Extension/manifest.json"), to: resources.appendingPathComponent("manifest.json"))
        let foreign: [String: Any] = ["name": "another.host", "allowed_origins": ["chrome-extension://foreign/"]]
        let foreignData = try JSONSerialization.data(withJSONObject: foreign)
        try foreignData.write(to: hostURL)
        do { try MacBeatsChromeSetup.prepare(bundle: bundle, home: home); preconditionFailure("Foreign registration must be retained") }
        catch MacBeatsChromeSetup.SetupError.foreignManifest { checks += 1 }
        let retained = try Data(contentsOf: hostURL)
        expect(retained == foreignData, "Foreign manifest is untouched")
        try fm.removeItem(at: hostURL)
        try fm.removeItem(at: resources.appendingPathComponent("web-probe.js"))
        do { try MacBeatsChromeSetup.prepare(bundle: bundle, home: home); preconditionFailure("Missing web adapter must not install silently") }
        catch MacBeatsChromeSetup.SetupError.incompleteApp { checks += 1 }
        try fm.copyItem(at: URL(fileURLWithPath: "Extension/web-probe.js"), to: resources.appendingPathComponent("web-probe.js"))
        try fm.removeItem(at: resources.appendingPathComponent("worker.mjs"))
        do { try MacBeatsChromeSetup.prepare(bundle: bundle, home: home); preconditionFailure("Incomplete app must be rejected") }
        catch MacBeatsChromeSetup.SetupError.incompleteApp { checks += 1 }
        let output = URL(fileURLWithPath: "build/music-apps-1.14/setup")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let report: [String: Any] = ["passed": true, "checks": checks, "scope": "Temporary app/home; fresh setup, repair, scoped permissions, missing resources and foreign ownership. No real Chrome settings or OS permission changed."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("installer.json"))
        print("PASS \(checks) setup installer checks; no user settings changed")
    }
}
