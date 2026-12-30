import Foundation

/// Saved comps as JSON files, one per comp. The app and its MCP server, which
/// run as separate processes, meet only here.
public struct CompStore: Sendable {
    public let directoryURL: URL

    public static func defaultDirectoryURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TFTHelper/Comps", isDirectory: true)
    }

    public init(directoryURL: URL = CompStore.defaultDirectoryURL()) {
        self.directoryURL = directoryURL
    }

    public func fileURL(for id: UUID) -> URL {
        directoryURL.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    }

    public func createDirectory() throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    /// Newest change first. Files that don't load are skipped.
    public func list() -> [Comp] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directoryURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { try? Self.read($0) }
            .sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) }
    }

    public func load(_ id: UUID) -> Comp? {
        try? Self.read(fileURL(for: id))
    }

    public func save(_ comp: Comp) throws {
        try createDirectory()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(comp).write(to: fileURL(for: comp.id), options: .atomic)
    }

    /// Moves the comp to the Trash, so a wrong click can be undone in Finder.
    public func moveToTrash(_ id: UUID) throws {
        try FileManager.default.trashItem(at: fileURL(for: id), resultingItemURL: nil)
    }

    private static func read(_ url: URL) throws -> Comp {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Comp.self, from: Data(contentsOf: url))
    }
}
