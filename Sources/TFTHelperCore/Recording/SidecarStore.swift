import Foundation

// MARK: - Sidecar schema

public struct Stamp: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let timestampSeconds: Double
    public let label: String?

    public var timestamp: Double { timestampSeconds }

    public init(timestampSeconds: Double, label: String? = nil, id: UUID = UUID()) {
        self.id = id
        self.timestampSeconds = timestampSeconds
        self.label = label
    }
}

public struct RiotFinalUnit: Codable, Hashable, Sendable {
    public let characterId: String
    public let name: String?
    public let tier: Int?
    public let items: [String]

    public init(characterId: String, name: String? = nil, tier: Int? = nil, items: [String] = []) {
        self.characterId = characterId
        self.name = name
        self.tier = tier
        self.items = items
    }
}

public struct RiotTraitSummary: Codable, Hashable, Sendable {
    public let name: String
    public let numUnits: Int
    public let tierCurrent: Int?
    public let tierTotal: Int?

    public init(name: String, numUnits: Int, tierCurrent: Int? = nil, tierTotal: Int? = nil) {
        self.name = name
        self.numUnits = numUnits
        self.tierCurrent = tierCurrent
        self.tierTotal = tierTotal
    }
}

/// Post-game TFT-MATCH-V1 enrichment. Deliberately excludes augment/legend
/// win rates and any live-game state.
public struct RiotMatchSummary: Codable, Hashable, Sendable {
    public let finalBoard: [RiotFinalUnit]
    public let items: [String]
    public let traits: [RiotTraitSummary]
    public let lastRound: Int?
    public let timeEliminated: Double?

    public init(
        finalBoard: [RiotFinalUnit] = [],
        items: [String] = [],
        traits: [RiotTraitSummary] = [],
        lastRound: Int? = nil,
        timeEliminated: Double? = nil
    ) {
        self.finalBoard = finalBoard
        self.items = items
        self.traits = traits
        self.lastRound = lastRound
        self.timeEliminated = timeEliminated
    }
}

public struct Sidecar: Codable, Identifiable, Hashable, Sendable {
    public let matchId: String
    public var startedAt: Date
    public var endedAt: Date?
    public var durationSeconds: Double
    public var placement: Int?
    public var stamps: [Stamp]
    public var riotMatchSummary: RiotMatchSummary?
    public var starred: Bool

    public var id: String { matchId }
    public var isStarred: Bool {
        get { starred }
        set { starred = newValue }
    }

    public init(
        matchId: String,
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        durationSeconds: Double = 0,
        placement: Int? = nil,
        stamps: [Stamp] = [],
        riotMatchSummary: RiotMatchSummary? = nil,
        starred: Bool = false
    ) {
        self.matchId = matchId
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.placement = placement
        self.stamps = stamps
        self.riotMatchSummary = riotMatchSummary
        self.starred = starred
    }

    private enum CodingKeys: String, CodingKey {
        case matchId
        case startedAt
        case endedAt
        case durationSeconds
        case placement
        case stamps
        case riotMatchSummary
        case starred
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.matchId = try container.decode(String.self, forKey: .matchId)
        self.startedAt = try container.decode(Date.self, forKey: .startedAt)
        self.endedAt = try container.decodeIfPresent(Date.self, forKey: .endedAt)
        self.durationSeconds = try container.decodeIfPresent(Double.self, forKey: .durationSeconds) ?? 0
        self.placement = try container.decodeIfPresent(Int.self, forKey: .placement)
        self.stamps = try container.decodeIfPresent([Stamp].self, forKey: .stamps) ?? []
        self.riotMatchSummary = try container.decodeIfPresent(RiotMatchSummary.self, forKey: .riotMatchSummary)
        self.starred = try container.decodeIfPresent(Bool.self, forKey: .starred) ?? false
    }
}

// MARK: - Sidecar store

public final class SidecarStore {
    public let directoryURL: URL
    private let fileManager: FileManager

    public static func defaultDirectoryURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies", isDirectory: true)
            .appendingPathComponent("TFTHelper", isDirectory: true)
    }

    public init(directoryURL: URL? = nil, fileManager: FileManager = .default) throws {
        self.directoryURL = directoryURL ?? Self.defaultDirectoryURL()
        self.fileManager = fileManager
        try fileManager.createDirectory(at: self.directoryURL, withIntermediateDirectories: true)
    }

    public func sidecarURL(forMatchID matchID: String) -> URL {
        directoryURL.appendingPathComponent("\(Self.fileBaseName(for: matchID)).json")
    }

    public func videoURL(forMatchID matchID: String) -> URL {
        directoryURL.appendingPathComponent("\(Self.fileBaseName(for: matchID)).mp4")
    }

    public func pathPair(forMatchID matchID: String) -> (videoURL: URL, sidecarURL: URL) {
        (videoURL(forMatchID: matchID), sidecarURL(forMatchID: matchID))
    }

    private static func fileBaseName(for matchID: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let scalars = matchID.unicodeScalars.map { scalar -> Character in
            allowed.contains(scalar) ? Character(scalar) : "_"
        }
        let cleaned = String(scalars)
        return cleaned.isEmpty ? "recording" : cleaned
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public func write(_ sidecar: Sidecar) throws {
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try Self.makeEncoder().encode(sidecar)
        try data.write(to: sidecarURL(forMatchID: sidecar.matchId), options: .atomic)
    }

    public func load(matchID: String) throws -> Sidecar? {
        let url = sidecarURL(forMatchID: matchID)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try load(from: url)
    }

    public func load(from url: URL) throws -> Sidecar {
        let data = try Data(contentsOf: url)
        return try Self.makeDecoder().decode(Sidecar.self, from: data)
    }

    public func list() throws -> [Sidecar] {
        guard fileManager.fileExists(atPath: directoryURL.path) else { return [] }
        let urls = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        let decoder = Self.makeDecoder()
        var sidecars: [Sidecar] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            if let data = try? Data(contentsOf: url),
               let sidecar = try? decoder.decode(Sidecar.self, from: data) {
                sidecars.append(sidecar)
            }
        }
        return sidecars.sorted { lhs, rhs in
            if lhs.startedAt != rhs.startedAt {
                return lhs.startedAt > rhs.startedAt
            }
            return lhs.matchId < rhs.matchId
        }
    }

    @discardableResult
    public func update(
        matchID: String,
        _ mutate: (inout Sidecar) throws -> Void
    ) throws -> Sidecar {
        guard var sidecar = try load(matchID: matchID) else {
            throw SidecarStoreError.notFound(matchID)
        }
        try mutate(&sidecar)
        try write(sidecar)
        return sidecar
    }

    @discardableResult
    public func appendStamp(
        matchID: String,
        timestampSeconds: Double,
        label: String? = nil
    ) throws -> Sidecar {
        let stamp = Stamp(timestampSeconds: timestampSeconds, label: label)
        return try update(matchID: matchID) { sidecar in
            sidecar.stamps.append(stamp)
        }
    }

    @discardableResult
    public func setStarred(_ starred: Bool, matchID: String) throws -> Sidecar {
        try update(matchID: matchID) { sidecar in
            sidecar.starred = starred
        }
    }

    public func delete(matchID: String) throws {
        let pair = pathPair(forMatchID: matchID)
        for url in [pair.videoURL, pair.sidecarURL] where fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }
}

public enum SidecarStoreError: Error, LocalizedError {
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let id):
            return "No sidecar found for recording \(id)."
        }
    }
}

// MARK: - Rolling retention

public final class RetentionManager {
    public let directoryURL: URL
    public let maxGames: Int
    private let fileManager: FileManager

    public init(
        directoryURL: URL? = nil,
        maxGames: Int = 20,
        fileManager: FileManager = .default
    ) throws {
        self.directoryURL = directoryURL ?? SidecarStore.defaultDirectoryURL()
        self.maxGames = max(1, maxGames)
        self.fileManager = fileManager
        try fileManager.createDirectory(at: self.directoryURL, withIntermediateDirectories: true)
    }

    private struct RecordingEntry {
        let baseName: String
        let startedAt: Date
        let starred: Bool
        let videoURL: URL?
        let sidecarURL: URL?
    }

    /// Enforces the rolling cap, deleting oldest unstarred `.mp4` + `.json`
    /// pairs while never deleting starred recordings. Returns deleted files.
    @discardableResult
    public func enforceLimit() throws -> [URL] {
        guard fileManager.fileExists(atPath: directoryURL.path) else { return [] }
        let urls = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )

        var videosByBase: [String: URL] = [:]
        var sidecarsByBase: [String: URL] = [:]
        var bases = Set<String>()
        for url in urls {
            let ext = url.pathExtension.lowercased()
            let base = url.deletingPathExtension().lastPathComponent
            if ext == "mp4" {
                videosByBase[base] = url
                bases.insert(base)
            } else if ext == "json" {
                sidecarsByBase[base] = url
                bases.insert(base)
            }
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var entries: [RecordingEntry] = []
        for base in bases {
            let sidecarURL = sidecarsByBase[base]
            let videoURL = videosByBase[base]
            var startedAt: Date?
            var starred = false
            if let sidecarURL,
               let data = try? Data(contentsOf: sidecarURL),
               let sidecar = try? decoder.decode(Sidecar.self, from: data) {
                startedAt = sidecar.startedAt
                starred = sidecar.starred
            }
            if startedAt == nil {
                if let videoURL,
                   let values = try? videoURL.resourceValues(forKeys: [.contentModificationDateKey]),
                   let modified = values.contentModificationDate {
                    startedAt = modified
                } else if let sidecarURL,
                          let values = try? sidecarURL.resourceValues(forKeys: [.contentModificationDateKey]),
                          let modified = values.contentModificationDate {
                    startedAt = modified
                }
            }
            entries.append(
                RecordingEntry(
                    baseName: base,
                    startedAt: startedAt ?? Date.distantPast,
                    starred: starred,
                    videoURL: videoURL,
                    sidecarURL: sidecarURL
                )
            )
        }

        entries.sort { lhs, rhs in
            if lhs.startedAt != rhs.startedAt {
                return lhs.startedAt < rhs.startedAt
            }
            return lhs.baseName < rhs.baseName
        }

        var deleted: [URL] = []
        var remainingCount = entries.count
        var index = 0
        while remainingCount > maxGames, index < entries.count {
            let entry = entries[index]
            index += 1
            guard !entry.starred else { continue }
            if let sidecarURL = entry.sidecarURL,
               fileManager.fileExists(atPath: sidecarURL.path) {
                try fileManager.removeItem(at: sidecarURL)
                deleted.append(sidecarURL)
            }
            if let videoURL = entry.videoURL,
               fileManager.fileExists(atPath: videoURL.path) {
                try fileManager.removeItem(at: videoURL)
                deleted.append(videoURL)
            }
            remainingCount -= 1
        }

        return deleted
    }

    /// Alias used by UI/tests.
    @discardableResult
    public func prune() throws -> [URL] {
        try enforceLimit()
    }
}
