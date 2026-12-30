import Foundation
import TFTHelperCore

/// Opens the app, or, when Claude starts this program with `--mcp`, serves the
/// saved comps over standard input and output without any window.
@main
@MainActor
enum EntryPoint {
    static func main() {
        if CommandLine.arguments.dropFirst().contains(ClaudeExtension.argument) {
            serve()
        } else {
            TFTHelperApp.main()
        }
    }

    private static func serve() {
        do {
            MCPServer(catalog: try CompCatalog.loadBundled(), version: ClaudeConnection.appVersion).run()
        } catch {
            FileHandle.standardError.write(Data("TFT Helper: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}
