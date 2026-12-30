import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Riot's item icons on this Mac. They come from Data Dragon, the public files
/// Riot offers to apps like this one, once per patch, and the requests say
/// nothing about the user.
public struct ItemIcons: Sendable {
    static let server = "https://ddragon.leagueoflegends.com/cdn"
    /// Far more than an icon needs.
    static let maxBytes = 2_000_000

    let patch: String
    let directoryURL: URL

    public static func defaultDirectoryURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TFTHelper/ItemIcons", isDirectory: true)
    }

    public init(patch: String, directoryURL: URL = ItemIcons.defaultDirectoryURL()) {
        self.patch = patch
        self.directoryURL = directoryURL.appendingPathComponent(patch, isDirectory: true)
    }

    /// Where an item's icon is, once downloaded.
    public func fileURL(for itemID: String) -> URL {
        directoryURL.appendingPathComponent(itemID).appendingPathExtension("png")
    }

    /// Everything Riot has for this patch is here, so nothing is asked again.
    public var isComplete: Bool { FileManager.default.fileExists(atPath: completeURL.path) }

    private var completeURL: URL { directoryURL.appendingPathComponent("complete") }

    /// Downloads the icons that aren't here yet, one at a time.
    ///
    /// - Parameters:
    ///   - mayRequest: Asked right before every request. False stops the download.
    ///   - saved: Called after every icon.
    /// - Throws: If it stopped early. What was saved stays, and the next call goes on from there.
    public func download(
        _ itemIDs: [String],
        transport: any HTTPTransport,
        mayRequest: @escaping @MainActor @Sendable () -> Bool,
        saved: @escaping @MainActor @Sendable () -> Void
    ) async throws {
        guard !isComplete else { return }
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        func get(_ path: String) async throws -> Data? {
            try Task.checkCancellation()
            guard await mayRequest() else { throw CancellationError() }
            guard let url = URL(string: "\(Self.server)/\(patch)/\(path)") else { return nil }
            let response = try await transport.send(URLRequest(url: url))
            switch response.status {
            case 200: return response.body
            // Data Dragon answers 403 for a file it doesn't have.
            case 403, 404: return nil
            default: throw URLError(.badServerResponse)
            }
        }

        guard let list = try await get("data/en_US/tft-item.json") else { throw URLError(.fileDoesNotExist) }
        let paths = try Self.imagePaths(in: list)
        for id in itemIDs where !FileManager.default.fileExists(atPath: fileURL(for: id).path) {
            guard let path = paths[id], let image = try await get(path), Self.isPNG(image) else { continue }
            try image.write(to: fileURL(for: id), options: .atomic)
            await saved()
        }
        try Data().write(to: completeURL)
    }

    /// Item ID to "img/tft-item/DA_BlueBuff.png".
    static func imagePaths(in list: Data) throws -> [String: String] {
        struct Items: Decodable {
            struct Item: Decodable {
                struct Image: Decodable {
                    let full: String?
                    let group: String?
                }

                let id: String?
                let image: Image?
            }

            let data: [String: Item]
        }

        var paths: [String: String] = [:]
        for (key, item) in try JSONDecoder().decode(Items.self, from: list).data {
            guard let full = item.image?.full, let group = item.image?.group,
                  isPlain(full), full.hasSuffix(".png"), isPlain(group) else { continue }
            paths[item.id ?? key] = "img/\(group)/\(full)"
        }
        return paths
    }

    /// Only what a file name needs, so the list can't point anywhere else.
    private static func isPlain(_ name: String) -> Bool {
        name.range(of: "^[A-Za-z0-9_-][A-Za-z0-9_.-]*$", options: .regularExpression) != nil && !name.contains("..")
    }

    private static func isPNG(_ data: Data) -> Bool {
        data.count <= maxBytes && data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    }
}
