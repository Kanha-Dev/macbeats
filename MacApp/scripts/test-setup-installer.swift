import Foundation

@main struct SetupInstallerTests {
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
        expect(destination.path.hasSuffix("Library/Application Support/Mac Beats/Extension"), "Visible extension path uses Mac Beats")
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
        let appOnlyHome = temporary.appendingPathComponent("App only Home")
        try MacBeatsChromeSetup.validateExtension(bundle: bundle, home: appOnlyHome)
        expect(!fm.fileExists(atPath: appOnlyHome.path), "Read-only extension preflight creates nothing")
        let appOnlyFolder = try MacBeatsChromeSetup.prepareExtension(bundle: bundle, home: appOnlyHome)
        expect(fm.fileExists(atPath: appOnlyFolder.appendingPathComponent("manifest.json").path), "App-only preparation installs the same verified extension")
        expect(!fm.fileExists(atPath: appOnlyHome.appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts").path), "App-only preparation never changes host registration")

        let legacy = MacBeatsChromeSetup.legacyExtensionFolder(home: home)
        try fm.createDirectory(at: legacy, withIntermediateDirectories: true)
        for name in MacBeatsChromeSetup.runtimeFiles { try fm.copyItem(at: resources.appendingPathComponent(name), to: legacy.appendingPathComponent(name)) }
        let legacyNotes = legacy.appendingPathComponent("my-notes.txt")
        try Data("Preserve legacy notes".utf8).write(to: legacyNotes)
        try Data("outdated runtime".utf8).write(to: legacy.appendingPathComponent("probe.js"))
        try MacBeatsChromeSetup.prepare(bundle: bundle, home: home)
        for name in MacBeatsChromeSetup.runtimeFiles {
            let expected = try Data(contentsOf: resources.appendingPathComponent(name))
            let observed = try Data(contentsOf: legacy.appendingPathComponent(name))
            expect(expected == observed, "Existing loaded legacy path receives rolled-back runtime: \(name)")
        }
        let retainedLegacyNotes = try String(contentsOf: legacyNotes, encoding: .utf8)
        expect(retainedLegacyNotes == "Preserve legacy notes", "Legacy repair retains unrelated files")
        let foreignLegacy = Data("{\"name\":\"Foreign extension\"}".utf8)
        try foreignLegacy.write(to: legacy.appendingPathComponent("manifest.json"))
        try MacBeatsChromeSetup.prepare(bundle: bundle, home: home)
        let retainedLegacyManifest = try Data(contentsOf: legacy.appendingPathComponent("manifest.json"))
        expect(retainedLegacyManifest == foreignLegacy, "Unrecognized legacy folder remains untouched")
        try fm.removeItem(at: legacy)
        let externalLegacy = temporary.appendingPathComponent("Linked legacy target")
        try fm.createDirectory(at: externalLegacy, withIntermediateDirectories: true)
        try Data("Never follow links".utf8).write(to: externalLegacy.appendingPathComponent("probe.js"))
        try fm.createSymbolicLink(at: legacy, withDestinationURL: externalLegacy)
        try MacBeatsChromeSetup.prepare(bundle: bundle, home: home)
        let retainedLinkedLegacy = try String(contentsOf: externalLegacy.appendingPathComponent("probe.js"), encoding: .utf8)
        expect(retainedLinkedLegacy == "Never follow links", "Legacy symlink target is untouched")
        try fm.removeItem(at: legacy)

        let foreignHome = temporary.appendingPathComponent("Foreign canonical Home")
        let foreignFolder = MacBeatsChromeSetup.extensionFolder(home: foreignHome)
        try fm.createDirectory(at: foreignFolder, withIntermediateDirectories: true)
        try Data("Keep foreign files".utf8).write(to: foreignFolder.appendingPathComponent("notes.txt"))
        do { try MacBeatsChromeSetup.prepare(bundle: bundle, home: foreignHome); preconditionFailure("Unowned canonical folder must not be replaced") }
        catch MacBeatsChromeSetup.SetupError.foreignExtensionFolder { checks += 1 }
        let retainedForeignFiles = try fm.contentsOfDirectory(atPath: foreignFolder.path)
        expect(retainedForeignFiles == ["notes.txt"], "Foreign canonical contents remain exact")

        let linkedAsset = destination.appendingPathComponent("probe.js")
        let externalAsset = temporary.appendingPathComponent("External asset.js")
        try Data("Do not overwrite me".utf8).write(to: externalAsset)
        try fm.removeItem(at: linkedAsset)
        try fm.createSymbolicLink(at: linkedAsset, withDestinationURL: externalAsset)
        do { try MacBeatsChromeSetup.prepare(bundle: bundle, home: home); preconditionFailure("Canonical asset links must not be followed") }
        catch MacBeatsChromeSetup.SetupError.unsafeLocation { checks += 1 }
        let retainedExternalAsset = try String(contentsOf: externalAsset, encoding: .utf8)
        expect(retainedExternalAsset == "Do not overwrite me", "Canonical asset symlink target is untouched")
        try fm.removeItem(at: linkedAsset)
        try fm.copyItem(at: resources.appendingPathComponent("probe.js"), to: linkedAsset)
        let linkedHome = temporary.appendingPathComponent("Linked canonical Home")
        let canonicalParent = MacBeatsChromeSetup.extensionFolder(home: linkedHome).deletingLastPathComponent()
        try fm.createDirectory(at: canonicalParent.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: canonicalParent, withDestinationURL: externalLegacy)
        do { try MacBeatsChromeSetup.prepare(bundle: bundle, home: linkedHome); preconditionFailure("Canonical ancestor links must not be followed") }
        catch MacBeatsChromeSetup.SetupError.unsafeLocation { checks += 1 }
        let retainedExternalFiles = try fm.contentsOfDirectory(atPath: externalLegacy.path)
        expect(retainedExternalFiles == ["probe.js"], "Linked canonical ancestor target gains no files")
        var manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: resources.appendingPathComponent("manifest.json"))) as! [String: Any]
        let ownedKey = manifest["key"]
        manifest["key"] = "another public key"
        try JSONSerialization.data(withJSONObject: manifest).write(to: resources.appendingPathComponent("manifest.json"))
        do { try MacBeatsChromeSetup.prepare(bundle: bundle, home: home); preconditionFailure("Another extension identity must be rejected") }
        catch MacBeatsChromeSetup.SetupError.invalidExtension { checks += 1 }
        manifest["key"] = ownedKey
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
        try fm.removeItem(at: resources.appendingPathComponent("worker.mjs"))
        do { try MacBeatsChromeSetup.prepare(bundle: bundle, home: home); preconditionFailure("Incomplete app must be rejected") }
        catch MacBeatsChromeSetup.SetupError.incompleteApp { checks += 1 }
        let output = URL(fileURLWithPath: "build/setup-1.10")
        try fm.createDirectory(at: output, withIntermediateDirectories: true)
        let report: [String: Any] = ["passed": true, "checks": checks, "scope": "Temporary app/home; fresh setup, repair, scoped permissions, missing resources and foreign ownership. No real Chrome settings or OS permission changed."]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("installer.json"))
        print("PASS \(checks) setup installer checks; no user settings changed")
    }
}
