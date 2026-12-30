import Foundation

/// A Model Context Protocol server over standard input and output, which Claude
/// starts on this Mac. It opens no port, and reaches only the saved comps.
///
/// It serves both kinds of client: those that open with `initialize` and those
/// that send their protocol version with every request (2026-07-28 and later).
public struct MCPServer {
    static let modernVersion = "2026-07-28"
    static let legacyVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    static let versionKey = "io.modelcontextprotocol/protocolVersion"

    private let tools: CompTools
    private let info: JSONValue

    public init(store: CompStore = CompStore(), catalog: CompCatalog, version: String) {
        tools = CompTools(store: store, catalog: catalog)
        info = ["name": "tft-helper", "title": "TFT Helper", "version": .string(version)]
    }

    /// Answers until the client closes standard input.
    public func run() {
        while let line = readLine(strippingNewline: true) {
            guard let answer = respond(to: line) else { continue }
            FileHandle.standardOutput.write(Data((answer + "\n").utf8))
        }
    }

    /// The answer to one message, or nil if it needs none.
    func respond(to line: String) -> String? {
        guard !line.allSatisfy(\.isWhitespace) else { return nil }
        guard let message = try? JSONDecoder().decode(JSONValue.self, from: Data(line.utf8)) else {
            return Self.encode(id: .null, failure: Failure(code: -32700, message: "Parse error"))
        }
        guard case .object(let fields) = message, let method = fields["method"]?.string else {
            // A response, which this server never waits for, or not a message.
            let isResponse = message["result"] != nil || message["error"] != nil
            return isResponse
                ? nil : Self.encode(id: .null, failure: Failure(code: -32600, message: "Invalid request"))
        }
        // Without an ID it is a notification.
        guard let id = fields["id"] else { return nil }
        do {
            return Self.encode(id: id, result: try result(of: method, params: fields["params"]))
        } catch let failure as Failure {
            return Self.encode(id: id, failure: failure)
        } catch {
            return Self.encode(id: id, failure: Failure(code: -32603, message: error.localizedDescription))
        }
    }

    // MARK: - Methods

    struct Failure: Error {
        let code: Int
        let message: String
        var data: JSONValue?
    }

    private func result(of method: String, params: JSONValue?) throws -> JSONValue {
        let version = params?["_meta"]?[Self.versionKey]?.string
        if let version, version != Self.modernVersion {
            throw Failure(
                code: -32022, message: "Unsupported protocol version",
                data: ["supported": [.string(Self.modernVersion)], "requested": .string(version)]
            )
        }
        switch method {
        case "initialize":
            let wanted = params?["protocolVersion"]?.string ?? ""
            let agreed = Self.legacyVersions.contains(wanted) ? wanted : Self.legacyVersions[0]
            return [
                "protocolVersion": .string(agreed),
                "capabilities": ["tools": [:]],
                "serverInfo": info,
                "instructions": .string(CompTools.instructions)
            ]
        case "server/discover":
            return modern([
                "supportedVersions": [.string(Self.modernVersion)],
                "capabilities": ["tools": [:]],
                "instructions": .string(CompTools.instructions)
            ], cached: true)
        case "ping":
            return [:]
        case "tools/list":
            let list: [String: JSONValue] = ["tools": .array(CompTools.definitions)]
            return version == nil ? .object(list) : modern(list, cached: true)
        case "tools/call":
            guard let name = params?["name"]?.string,
                  let answer = tools.call(name, arguments: params?["arguments"] ?? [:]) else {
                throw Failure(code: -32602, message: "Unknown tool")
            }
            let content: [String: JSONValue] = [
                "content": [["type": "text", "text": .string(answer.text)]],
                "isError": .bool(answer.isError)
            ]
            return version == nil ? .object(content) : modern(content, cached: false)
        default:
            throw Failure(code: -32601, message: "Method not found")
        }
    }

    /// Adds what 2026-07-28 requires of every result.
    private func modern(_ fields: [String: JSONValue], cached: Bool) -> JSONValue {
        var fields = fields
        fields["resultType"] = "complete"
        fields["_meta"] = ["io.modelcontextprotocol/serverInfo": info]
        if cached {
            // The tools change only with an update of the app.
            fields["ttlMs"] = 3_600_000
            fields["cacheScope"] = "public"
        }
        return .object(fields)
    }

    // MARK: - Messages

    private static func encode(id: JSONValue, result: JSONValue) -> String? {
        try? JSONValue.object(["jsonrpc": "2.0", "id": id, "result": result]).text()
    }

    private static func encode(id: JSONValue, failure: Failure) -> String? {
        var error: [String: JSONValue] = ["code": .int(failure.code), "message": .string(failure.message)]
        error["data"] = failure.data
        return try? JSONValue.object(["jsonrpc": "2.0", "id": id, "error": .object(error)]).text()
    }
}
