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
    /// Riot's colour for the tier: 1 bronze, 2 silver, 3 gold, 4 prismatic.
    public let style: Int?

    public init(name: String, numUnits: Int, tierCurrent: Int? = nil, tierTotal: Int? = nil, style: Int? = nil) {
        self.name = name
        self.numUnits = numUnits
        self.tierCurrent = tierCurrent
        self.tierTotal = tierTotal
        self.style = style
    }
}

/// The user's own result, from Riot's match data. Files from older versions
/// lack the later fields, so every new field must be optional.
public struct RiotMatchSummary: Codable, Hashable, Sendable {
    public let finalBoard: [RiotFinalUnit]
    public let items: [String]
    public let traits: [RiotTraitSummary]
    public let lastRound: Int?
    public let timeEliminated: Double?
    public let placement: Int?
    public let level: Int?

    public init(
        finalBoard: [RiotFinalUnit] = [],
        items: [String] = [],
        traits: [RiotTraitSummary] = [],
        lastRound: Int? = nil,
        timeEliminated: Double? = nil,
        placement: Int? = nil,
        level: Int? = nil
    ) {
        self.finalBoard = finalBoard
        self.items = items
        self.traits = traits
        self.lastRound = lastRound
        self.timeEliminated = timeEliminated
        self.placement = placement
        self.level = level
    }
}

public struct Sidecar: Codable, Identifiable, Hashable, Sendable {
    public let matchId: String
    /// Shared by the files of one game, when an interruption split it. Nil in
    /// older files and for recordings made without the game running.
    public let gameId: String?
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
        gameId: String? = nil,
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        durationSeconds: Double = 0,
        placement: Int? = nil,
        stamps: [Stamp] = [],
        riotMatchSummary: RiotMatchSummary? = nil,
        starred: Bool = false
    ) {
        self.matchId = matchId
        self.gameId = gameId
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
        case gameId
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
        self.gameId = try container.decodeIfPresent(String.self, forKey: .gameId)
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
        pathPair(forMatchID: matchID).sidecarURL
    }

    public func videoURL(forMatchID matchID: String) -> URL {
        pathPair(forMatchID: matchID).videoURL
    }

    public func pathPair(forMatchID matchID: String) -> (videoURL: URL, sidecarURL: URL) {
        Self.pathPair(forMatchID: matchID, in: directoryURL)
    }

    /// The paths alone, without touching the disk.
    public static func pathPair(forMatchID matchID: String, in directoryURL: URL) -> (videoURL: URL, sidecarURL: URL) {
        let base = directoryURL.appendingPathComponent(fileBaseName(for: matchID))
        return (base.appendingPathExtension("mp4"), base.appendingPathExtension("json"))
    }

    /// File name (without extension) that this app uses for a recording.
    static func fileBaseName(for matchID: String) -> String {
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
        let sidecar: Sidecar
        let sidecarURL: URL
        let videoURL: URL
    }

    /// Enforces the rolling cap by deleting the oldest unstarred recordings
    /// (`.mp4` + `.json`). Returns the deleted files.
    ///
    /// Only a sidecar this app wrote identifies a recording: a `.json` that
    /// decodes as a `Sidecar` and carries its own file name as `matchId`, plus
    /// the `.mp4` of the same name. Any other file in the folder is neither
    /// counted nor touched, because it can't be told apart from a file the user
    /// put there. Never deleted: starred recordings, `protectedMatchIDs` (the
    /// active recording), and the newest game, which would otherwise be lost as
    /// soon as it ends once starred recordings fill the cap.
    @discardableResult
    public func enforceLimit(protecting protectedMatchIDs: Set<String> = []) throws -> [URL] {
        guard fileManager.fileExists(atPath: directoryURL.path) else { return [] }
        let entries = try recordingEntries()
        let excess = Set(Self.excess(
            in: entries.map(\.sidecar), limit: maxGames, protecting: protectedMatchIDs
        ).map(\.matchId))

        var deleted: [URL] = []
        var firstError: Error?
        for entry in entries where excess.contains(entry.sidecar.matchId) {
            do {
                // Video first: if removing it fails, the sidecar stays and the
                // recording is still listed and can be removed later.
                for url in [entry.videoURL, entry.sidecarURL] where fileManager.fileExists(atPath: url.path) {
                    try fileManager.removeItem(at: url)
                    deleted.append(url)
                }
            } catch {
                // One locked file must not stop the rest from being pruned.
                firstError = firstError ?? error
            }
        }
        if let firstError { throw firstError }
        return deleted
    }

    /// The recordings to delete so that at most `limit` games remain, oldest
    /// first. The files of one game count once and are kept or deleted together.
    public static func excess(
        in recordings: [Sidecar],
        limit: Int,
        protecting protectedMatchIDs: Set<String> = []
    ) -> [Sidecar] {
        let games = Dictionary(grouping: recordings, by: \.gameKey).values
            .map { files in files.sorted { ($0.startedAt, $0.matchId) < ($1.startedAt, $1.matchId) } }
            .sorted { ($0[0].startedAt, $0[0].matchId) < ($1[0].startedAt, $1[0].matchId) }
        let removable = games.dropLast().filter { files in
            !files.contains { $0.starred || protectedMatchIDs.contains($0.matchId) }
        }
        return removable.prefix(max(0, games.count - max(1, limit))).flatMap { $0 }
    }

    /// Alias used by UI/tests.
    @discardableResult
    public func prune() throws -> [URL] {
        try enforceLimit()
    }

    /// This app's recordings, oldest first.
    private func recordingEntries() throws -> [RecordingEntry] {
        let urls = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return urls.compactMap { url -> RecordingEntry? in
            guard url.pathExtension == "json",
                  let data = try? Data(contentsOf: url),
                  let sidecar = try? decoder.decode(Sidecar.self, from: data),
                  SidecarStore.fileBaseName(for: sidecar.matchId) == url.deletingPathExtension().lastPathComponent else {
                return nil
            }
            return RecordingEntry(
                sidecar: sidecar,
                sidecarURL: url,
                videoURL: url.deletingPathExtension().appendingPathExtension("mp4")
            )
        }
        .sorted { lhs, rhs in
            if lhs.sidecar.startedAt != rhs.sidecar.startedAt {
                return lhs.sidecar.startedAt < rhs.sidecar.startedAt
            }
            return lhs.sidecar.matchId < rhs.sidecar.matchId
        }
    }
}
