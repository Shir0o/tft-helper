import AppKit
import TFTHelperCore

/// Hands Claude on this Mac what it needs to start the MCP server.
@MainActor
enum ClaudeConnection {
    enum Problem: LocalizedError {
        case notInstalled, claudeNotFound, extensionNotMade

        var errorDescription: String? {
            switch self {
            case .notInstalled: return "請先把 TFT Helper 移到「應用程式」資料夾，再重新打開。"
            case .claudeNotFound: return "這台 Mac 上找不到 Claude App。"
            case .extensionNotMade: return "無法建立 Claude 的擴充檔案，請再試一次。"
            }
        }
    }

    private static let claudeBundleID = "com.anthropic.claudefordesktop"

    nonisolated static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    static var terminalCommand: String {
        ClaudeExtension.terminalCommand(executablePath: executablePath)
    }

    private static var executablePath: String {
        Bundle.main.executableURL?.path ?? "/Applications/TFTHelper.app/Contents/MacOS/TFTHelperApp"
    }

    /// Makes the extension file and opens it in Claude, which asks before installing it.
    static func addToClaudeApp() async throws {
        // macOS runs an app straight from a download at a path that changes every time.
        guard !executablePath.contains("/AppTranslocation/") else { throw Problem.notInstalled }
        guard let claude = NSWorkspace.shared.urlForApplication(withBundleIdentifier: claudeBundleID) else {
            throw Problem.claudeNotFound
        }
        let bundle = try makeExtension(in: FileManager.default.temporaryDirectory)
        _ = try await NSWorkspace.shared.open(
            [bundle], withApplicationAt: claude, configuration: NSWorkspace.OpenConfiguration()
        )
    }

    private static func makeExtension(in directory: URL) throws -> URL {
        let files = FileManager.default
        let folder = directory.appendingPathComponent("tft-helper-\(UUID().uuidString)", isDirectory: true)
        let contents = folder.appendingPathComponent("contents", isDirectory: true)
        for (path, data) in try ClaudeExtension.files(executablePath: executablePath, version: appVersion) {
            let url = contents.appendingPathComponent(path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        let bundle = folder.appendingPathComponent("TFT Helper.mcpb")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = contents
        zip.arguments = ["-q", "-r", "-D", bundle.path, "."]
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw Problem.extensionNotMade }
        return bundle
    }
}
