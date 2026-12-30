import Foundation

/// What connects Claude on this Mac to the app's MCP server: an extension file
/// for the Claude app, or a command for Claude Code in Terminal. Both only tell
/// Claude how to start the installed app with `--mcp`, so they never need
/// replacing when the app is updated.
public enum ClaudeExtension {
    public static let argument = "--mcp"
    static let launcher = "server/start.sh"

    /// The files of an MCP bundle (.mcpb), by path inside it.
    public static func files(executablePath: String, version: String) throws -> [String: Data] {
        let server: JSONValue = [
            "type": "binary",
            "entry_point": .string(launcher),
            "mcp_config": ["command": "/bin/sh", "args": [.string("${__dirname}/" + launcher)]]
        ]
        let tools = CompTools.definitions.map { tool -> JSONValue in
            .object(["name": tool["name"] ?? .null, "description": tool["title"] ?? .null])
        }
        let manifest: JSONValue = .object([
            "manifest_version": "0.3",
            "name": "tft-helper",
            "display_name": "TFT Helper",
            "version": .string(version),
            "description": "Save Teamfight Tactics comps from a screenshot to TFT Helper on this Mac.",
            "author": ["name": "TFT Helper"],
            "server": server,
            "tools": .array(tools),
            "compatibility": ["platforms": ["darwin"]]
        ])
        let script = "#!/bin/sh\nexec \(shellQuoted(executablePath)) \(argument)\n"
        return ["manifest.json": Data(try manifest.text().utf8), launcher: Data(script.utf8)]
    }

    /// Adds the server to Claude Code for every folder.
    public static func terminalCommand(executablePath: String) -> String {
        "claude mcp add --scope user tft-helper -- \(shellQuoted(executablePath)) \(argument)"
    }

    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
