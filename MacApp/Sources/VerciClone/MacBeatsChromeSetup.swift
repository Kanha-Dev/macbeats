import Foundation

/// Prepares the user’s own local bridge. The visible folder uses the product
/// name; existing Chrome installations can keep their original loaded path.
/// Chrome consent and macOS permissions remain owned by those applications.
enum MacBeatsChromeSetup {
    static let hostName = "com.local.verciclone.bridge"
    static let extensionID = "mhicnpeinomfdcbmljepdiombjlgadgh"
    static let runtimeFiles = ["manifest.json", "content.js", "page-controls.js", "probe.js", "worker.mjs", "protocol.mjs",
                               "native-lyrics.js", "web-probe.js", "lyrics-panel.js", "lyrics-protocol.js", "popup.html", "popup.js", "popup.css"]
    private static let publicKey = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAytHrNTcnArMwyPL4hJePgd7OtdQ1PPgIjQcyGUbKNQT0E5oeRRQUrviGf+y1Ax+4ZOjJQgg4B53nJVB6KIIaPZ0U/I5u+ZVbkU31c5Y+jbJDdq38nv+uAy48YdPf6kv2tdVfEf/AJW3+t0kBRuf0zfSLDK6RO8QZpBM2bCm5s0ElF8OM3gygn1TBIuOpHm1s78r+eRjQU5TH1bD5dfXQj0PdLeoGYjWTYZD0q/H71nk7U+phkTdcreqpC7appyWaAli3izqQpwoTQwVrX9KEtwP+73IdUaqWh4mDc41+yaClybUUhYMDrpOYbpsCDWhVyNvZcZTzPR6h+VjueLeSkQIDAQAB"
    private static let sites = Set(["https://music.youtube.com/*", "https://open.spotify.com/*", "https://music.apple.com/*"])
    enum SetupError: LocalizedError {
        case incompleteApp, invalidExtension, foreignManifest
        case foreignExtensionFolder(String), unsafeLocation(String)
        var errorDescription: String? {
            switch self {
            case .incompleteApp: "The app is missing its Chrome bridge. Reinstall Mac Beats, then try again."
            case .invalidExtension: "The bundled Chrome extension could not be verified. Reinstall Mac Beats."
            case .foreignManifest: "Another app owns this bridge registration. Its files were kept."
            case .foreignExtensionFolder(let path): "The extension folder contains unrecognized files and was kept: \(path). Move that folder aside before setting up Mac Beats."
            case .unsafeLocation(let path): "Chrome setup kept a linked or unsafe location unchanged: \(path). Use a regular local folder for Mac Beats."
            }
        }
    }
    static func extensionFolder(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Library/Application Support/Mac Beats/Extension")
    }
    static func legacyExtensionFolder(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Library/Application Support/VerciClone/Extension")
    }
    private struct ExtensionPlan {
        let assets: [(String, Data)]
        let destination: URL
        let legacy: URL?
    }
    private static func isLink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }
    private static func safeLocation(_ url: URL, home: URL) throws {
        let base = home.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(base + "/") else { throw SetupError.unsafeLocation(path) }
        var cursor = home.standardizedFileURL
        for component in path.dropFirst(base.count + 1).split(separator: "/") {
            cursor.appendPathComponent(String(component))
            if isLink(cursor) { throw SetupError.unsafeLocation(cursor.path) }
        }
    }
    private static func validManifest(_ value: [String: Any]) -> Bool {
        value["name"] as? String == "Mac Beats · Music bridge" &&
        value["manifest_version"] as? Int == 3 &&
        value["permissions"] as? [String] == ["nativeMessaging"] &&
        Set(value["host_permissions"] as? [String] ?? []) == sites &&
        (value["host_permissions"] as? [String])?.count == 3 &&
        value["key"] as? String == publicKey
    }
    private static func existingFolderIsOwned(_ folder: URL, key: String) -> Bool {
        let file = folder.appendingPathComponent("manifest.json")
        guard (try? FileManager.default.attributesOfItem(atPath: file.path)[.type]) as? FileAttributeType == .typeRegular,
              let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              validManifest(object), object["key"] as? String == key else { return false }
        return true
    }
    private static func extensionPlan(bundle: URL, home: URL) throws -> ExtensionPlan {
        let fm = FileManager.default
        let executable = bundle.appendingPathComponent("Contents/MacOS/VerciBridge")
        let source = bundle.appendingPathComponent("Contents/Resources/ChromeExtension")
        guard fm.isExecutableFile(atPath: executable.path),
              runtimeFiles.allSatisfy({ fm.fileExists(atPath: source.appendingPathComponent($0).path) && !isLink(source.appendingPathComponent($0)) }) else {
            throw SetupError.incompleteApp
        }
        let data = try Data(contentsOf: source.appendingPathComponent("manifest.json"))
        guard let manifest = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              validManifest(manifest), let key = manifest["key"] as? String else { throw SetupError.invalidExtension }
        let destination = extensionFolder(home: home)
        try safeLocation(destination, home: home)
        func validateAssetLocations(_ folder: URL) throws {
            for name in runtimeFiles {
                let file = folder.appendingPathComponent(name)
                try safeLocation(file, home: home)
                if fm.fileExists(atPath: file.path),
                   try fm.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType != .typeRegular {
                    throw SetupError.unsafeLocation(file.path)
                }
            }
        }
        try validateAssetLocations(destination)
        if fm.fileExists(atPath: destination.path) {
            var directory: ObjCBool = false
            guard fm.fileExists(atPath: destination.path, isDirectory: &directory), directory.boolValue else {
                throw SetupError.foreignExtensionFolder(destination.path)
            }
            let entries = try fm.contentsOfDirectory(atPath: destination.path)
            guard entries.isEmpty || existingFolderIsOwned(destination, key: key) else {
                throw SetupError.foreignExtensionFolder(destination.path)
            }
        }
        let old = legacyExtensionFolder(home: home)
        // No aliases or moves: Chrome can reload its known path. Only the same
        // fixed-key extension is mirrored; unrelated or linked locations stay
        // untouched while the new canonical folder remains available.
        let safeLegacy = (try? safeLocation(old, home: home)) != nil && (try? validateAssetLocations(old)) != nil
        let legacy = safeLegacy && existingFolderIsOwned(old, key: key) ? old : nil
        let assets = try runtimeFiles.map { ($0, try Data(contentsOf: source.appendingPathComponent($0))) }
        return ExtensionPlan(assets: assets, destination: destination, legacy: legacy)
    }
    /// Read-only preflight used by the developer installer before app replacement.
    static func validateExtension(bundle: URL = Bundle.main.bundleURL,
                                  home: URL = FileManager.default.homeDirectoryForCurrentUser) throws {
        _ = try extensionPlan(bundle: bundle, home: home)
    }
    private static func publish(_ plan: ExtensionPlan) throws {
        let fm = FileManager.default
        for folder in [plan.destination, plan.legacy].compactMap({ $0 }) {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for (name, bytes) in plan.assets { try bytes.write(to: folder.appendingPathComponent(name), options: .atomic) }
        }
    }
    /// Shares the exact extension path/ownership logic with the CLI installer;
    /// app-only installs do not change native-host registration.
    @discardableResult static func prepareExtension(bundle: URL = Bundle.main.bundleURL,
                                                    home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> URL {
        let plan = try extensionPlan(bundle: bundle, home: home)
        try publish(plan)
        return plan.destination
    }
    @discardableResult static func prepare(bundle: URL = Bundle.main.bundleURL,
                                          home: URL = FileManager.default.homeDirectoryForCurrentUser) throws -> URL {
        let plan = try extensionPlan(bundle: bundle, home: home)
        let fm = FileManager.default
        let executable = bundle.appendingPathComponent("Contents/MacOS/VerciBridge")
        let hostFolder = home.appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts")
        let hostFile = hostFolder.appendingPathComponent(hostName + ".json")
        try safeLocation(hostFile, home: home)
        if fm.fileExists(atPath: hostFile.path) {
            guard let old = try JSONSerialization.jsonObject(with: Data(contentsOf: hostFile)) as? [String: Any],
                  old["name"] as? String == hostName,
                  old["allowed_origins"] as? [String] == ["chrome-extension://\(extensionID)/"] else { throw SetupError.foreignManifest }
        }
        try publish(plan)
        try fm.createDirectory(at: hostFolder, withIntermediateDirectories: true)
        let host: [String: Any] = ["name": hostName, "description": "YouTube Music, Spotify and Apple Music playback bridge for Mac Beats",
                                 "path": executable.path, "type": "stdio",
                                 "allowed_origins": ["chrome-extension://\(extensionID)/"]]
        try JSONSerialization.data(withJSONObject: host, options: [.prettyPrinted, .sortedKeys]).write(to: hostFile, options: .atomic)
        return plan.destination
    }
}
