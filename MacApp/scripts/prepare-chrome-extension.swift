import Foundation

/// Developer installer entry point; the shipped app calls the same Swift
/// implementation directly and never invokes a CLI or compiler.
@main enum PrepareChromeExtension {
    static func main() {
        let args = CommandLine.arguments
        guard args.count == 4, ["check", "write"].contains(args[1]) else {
            FileHandle.standardError.write(Data("Usage: prepare-chrome-extension check|write APP HOME\n".utf8))
            exit(2)
        }
        let app = URL(fileURLWithPath: args[2], isDirectory: true)
        let home = URL(fileURLWithPath: args[3], isDirectory: true)
        do {
            if args[1] == "check" { try MacBeatsChromeSetup.validateExtension(bundle: app, home: home) }
            else { print(try MacBeatsChromeSetup.prepareExtension(bundle: app, home: home).path) }
        } catch {
            FileHandle.standardError.write(Data("Mac Beats Chrome setup: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
