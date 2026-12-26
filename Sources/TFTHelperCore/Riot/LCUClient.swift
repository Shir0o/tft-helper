import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Transport

public struct HTTPResponse: Sendable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public init(statusCode: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }

    public var isSuccess: Bool {
        (200..<300).contains(statusCode)
    }
}

public enum HTTPTransportError: Error, LocalizedError, Sendable {
    case invalidResponse
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "The server returned a non-HTTP response."
        case .httpStatus(let status):
            return "Request failed with HTTP status \(status)."
        }
    }
}

public protocol HTTPTransport: Sendable {
    func get(_ url: URL, headers: [String: String]) async throws -> HTTPResponse
}

public final class URLSessionTransport: HTTPTransport, @unchecked Sendable {
    private let session: URLSession
    private let delegate: LocalTrustDelegate

    public init(timeout: TimeInterval = 5) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let delegate = LocalTrustDelegate()
        self.delegate = delegate
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    public func get(_ url: URL, headers: [String: String]) async throws -> HTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HTTPTransportError.invalidResponse
        }
        var responseHeaders: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let keyString = key as? String, let valueString = value as? String {
                responseHeaders[keyString] = valueString
            }
        }
        return HTTPResponse(statusCode: http.statusCode, headers: responseHeaders, body: data)
    }
}

private final class LocalTrustDelegate: NSObject, URLSessionDelegate {
#if canImport(Darwin)
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let host = challenge.protectionSpace.host.lowercased()
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           host == "127.0.0.1" || host == "localhost",
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
#endif
}

// MARK: - Lockfile

public struct Lockfile: Equatable, Sendable {
    public let processName: String
    public let pid: Int
    public let port: Int
    public let password: String
    public let scheme: String

    public init?(
        processName: String,
        pid: Int,
        port: Int,
        password: String,
        scheme: String = "https"
    ) {
        guard !password.isEmpty, port > 0 else { return nil }
        self.processName = processName
        self.pid = pid
        self.port = port
        self.password = password
        self.scheme = scheme
    }

    /// Parses `processName:PID:port:password:protocol`.
    public init?(rawValue: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5,
              let pid = Int(parts[1]),
              let port = Int(parts[2]),
              port > 0,
              !parts[3].isEmpty else {
            return nil
        }
        self.processName = parts[0]
        self.pid = pid
        self.port = port
        self.password = parts[3]
        self.scheme = parts[4].isEmpty ? "https" : parts[4]
    }

    public init?(contentsOf url: URL) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        self.init(rawValue: text)
    }

    public init?(at url: URL) {
        self.init(contentsOf: url)
    }

    public var baseURL: URL {
        URL(string: "\(scheme)://127.0.0.1:\(port)")!
    }

    public var authorizationHeader: String {
        let raw = "riot:\(password)"
        let data = Data(raw.utf8)
        return "Basic \(data.base64EncodedString())"
    }

    public static var defaultURLs: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            URL(fileURLWithPath: "/Applications/League of Legends.app/Contents/LoL/lockfile"),
            home.appendingPathComponent("Applications/League of Legends.app/Contents/LoL/lockfile")
        ]
    }

    public static func current() -> Lockfile? {
        for url in defaultURLs {
            if let lockfile = Lockfile(contentsOf: url) {
                return lockfile
            }
        }
        return nil
    }
}

// MARK: - LCU payloads

public enum GameflowPhase: String, Codable, CaseIterable, Sendable {
    case none = "None"
    case lobby = "Lobby"
    case matchmaking = "Matchmaking"
    case readyCheck = "ReadyCheck"
    case champSelect = "ChampSelect"
    case inProgress = "InProgress"
    case preEndOfGame = "PreEndOfGame"
    case endOfGame = "EndOfGame"
    case terminated = "Terminated"
    case unknown = "Unknown"

    public init(raw: String) {
        self = GameflowPhase(rawValue: raw) ?? .unknown
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self = GameflowPhase(raw: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct LCUSession: Codable, Equatable, Sendable {
    public let gameId: Int64?
    public let gameMode: String?
    public let queueId: Int?
    public let queueName: String?
    public let queueGameMode: String?

    public init(
        gameId: Int64? = nil,
        gameMode: String? = nil,
        queueId: Int? = nil,
        queueName: String? = nil,
        queueGameMode: String? = nil
    ) {
        self.gameId = gameId
        self.gameMode = gameMode
        self.queueId = queueId
        self.queueName = queueName
        self.queueGameMode = queueGameMode
    }

    public var isTFT: Bool {
        if let gameMode, gameMode.caseInsensitiveCompare("TFT") == .orderedSame {
            return true
        }
        if let queueGameMode, queueGameMode.caseInsensitiveCompare("TFT") == .orderedSame {
            return true
        }
        return false
    }

    private struct Root: Decodable {
        let gameData: GameData?
    }

    private struct GameData: Decodable {
        let gameId: Int64?
        let gameMode: String?
        let queue: Queue?
    }

    private struct Queue: Decodable {
        let id: Int?
        let name: String?
        let gameMode: String?
    }

    public static func parse(_ data: Data) throws -> LCUSession? {
        guard !data.isEmpty else { return nil }
        if String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            return nil
        }
        let root = try JSONDecoder().decode(Root.self, from: data)
        guard let gameData = root.gameData else { return nil }
        return LCUSession(
            gameId: gameData.gameId,
            gameMode: gameData.gameMode,
            queueId: gameData.queue?.id,
            queueName: gameData.queue?.name,
            queueGameMode: gameData.queue?.gameMode
        )
    }

    private enum CodingKeys: String, CodingKey {
        case gameId
        case gameMode
        case queueId
        case queueName
        case queueGameMode
        case gameData
    }

    private enum GameDataKeys: String, CodingKey {
        case gameId
        case gameMode
        case queue
    }

    private enum QueueKeys: String, CodingKey {
        case id
        case name
        case gameMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let gameData = try? container.nestedContainer(keyedBy: GameDataKeys.self, forKey: .gameData) {
            self.gameId = Self.decodeInt64(gameData, key: .gameId)
            self.gameMode = Self.decodeString(gameData, key: .gameMode)
            if let queue = try? gameData.nestedContainer(keyedBy: QueueKeys.self, forKey: .queue) {
                self.queueId = Self.decodeInt(queue, key: .id)
                self.queueName = Self.decodeString(queue, key: .name)
                self.queueGameMode = Self.decodeString(queue, key: .gameMode)
            } else {
                self.queueId = nil
                self.queueName = nil
                self.queueGameMode = nil
            }
        } else {
            self.gameId = Self.decodeInt64(container, key: .gameId)
            self.gameMode = Self.decodeString(container, key: .gameMode)
            self.queueId = Self.decodeInt(container, key: .queueId)
            self.queueName = Self.decodeString(container, key: .queueName)
            self.queueGameMode = Self.decodeString(container, key: .queueGameMode)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(gameId, forKey: .gameId)
        try container.encodeIfPresent(gameMode, forKey: .gameMode)
        try container.encodeIfPresent(queueId, forKey: .queueId)
        try container.encodeIfPresent(queueName, forKey: .queueName)
        try container.encodeIfPresent(queueGameMode, forKey: .queueGameMode)
    }

    private static func decodeInt64<K: CodingKey>(
        _ container: KeyedDecodingContainer<K>,
        key: K
    ) -> Int64? {
        if let value = try? container.decode(Int64.self, forKey: key) {
            return value
        }
        if let string = try? container.decode(String.self, forKey: key) {
            return Int64(string)
        }
        return nil
    }

    private static func decodeInt<K: CodingKey>(
        _ container: KeyedDecodingContainer<K>,
        key: K
    ) -> Int? {
        if let value = try? container.decode(Int.self, forKey: key) {
            return value
        }
        if let string = try? container.decode(String.self, forKey: key) {
            return Int(string)
        }
        return nil
    }

    private static func decodeString<K: CodingKey>(
        _ container: KeyedDecodingContainer<K>,
        key: K
    ) -> String? {
        try? container.decode(String.self, forKey: key)
    }
}

public struct TFTEoGStats: Codable, Equatable, Sendable {
    public let gameId: Int64?
    public let placement: Int?
    public let puuid: String?

    public init(gameId: Int64? = nil, placement: Int? = nil, puuid: String? = nil) {
        self.gameId = gameId
        self.placement = placement
        self.puuid = puuid
    }

    /// Placement is only accepted when it is in the valid TFT 1–8 range.
    public var normalizedPlacement: Int? {
        guard let placement, (1...8).contains(placement) else { return nil }
        return placement
    }

    private enum CodingKeys: String, CodingKey {
        case gameId
        case placement
        case puuid
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.gameId = Self.flexibleInt64(container, key: .gameId)
        self.placement = Self.flexibleInt(container, key: .placement)
        self.puuid = try? container.decodeIfPresent(String.self, forKey: .puuid)
    }

    private static func flexibleInt64(_ container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) -> Int64? {
        if let value = try? container.decodeIfPresent(Int64.self, forKey: key) {
            return value
        }
        if let string = try? container.decodeIfPresent(String.self, forKey: key) {
            return Int64(string)
        }
        return nil
    }

    private static func flexibleInt(_ container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) -> Int? {
        if let value = try? container.decodeIfPresent(Int.self, forKey: key) {
            return value
        }
        if let string = try? container.decodeIfPresent(String.self, forKey: key) {
            return Int(string)
        }
        return nil
    }

    /// LCU has shipped both an object and a player-stats array for this endpoint,
    /// so parse either shape and pick the entry for `puuid` when supplied.
    public static func parse(data: Data, puuid: String? = nil) throws -> TFTEoGStats? {
        guard !data.isEmpty else { return nil }
        let object = try JSONSerialization.jsonObject(with: data, options: [])
        let rootGameId = extractInt64((object as? [String: Any])?["gameId"])

        func parseEntry(_ dictionary: [String: Any]) -> TFTEoGStats? {
            guard let placement = extractInt(dictionary["placement"]) ?? extractInt(dictionary["finalPlacement"]) else {
                return nil
            }
            let entryPuuid = dictionary["puuid"] as? String
            let gameId = extractInt64(dictionary["gameId"]) ?? rootGameId
            return TFTEoGStats(gameId: gameId, placement: placement, puuid: entryPuuid)
        }

        if let dictionary = object as? [String: Any] {
            if let statsArray = (dictionary["stats"] as? [[String: Any]]) ?? (dictionary["playerStats"] as? [[String: Any]]) {
                let matching = statsArray.filter { entry in
                    guard let puuid else { return true }
                    return (entry["puuid"] as? String) == puuid
                }
                if let entry = matching.first ?? statsArray.first, let parsed = parseEntry(entry) {
                    return parsed
                }
            }
            if let nested = (dictionary["eogStats"] as? [String: Any]) ?? (dictionary["tftEoGStats"] as? [String: Any]),
               let parsed = parseEntry(nested) {
                return parsed
            }
            if let parsed = parseEntry(dictionary) {
                return parsed
            }
        } else if let array = object as? [[String: Any]] {
            let matching = array.filter { entry in
                guard let puuid else { return true }
                return (entry["puuid"] as? String) == puuid
            }
            if let entry = matching.first ?? array.first, let parsed = parseEntry(entry) {
                return parsed
            }
        }
        return nil
    }

    private static func extractInt(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func extractInt64(_ value: Any?) -> Int64? {
        if let int = value as? Int64 { return int }
        if let int = value as? Int { return Int64(int) }
        if let number = value as? NSNumber { return number.int64Value }
        if let string = value as? String { return Int64(string) }
        return nil
    }
}

public struct LiveClientGameStats: Codable, Equatable, Sendable {
    public let gameMode: String?
    public let gameTime: Double?
    public let mapNumber: Int?

    public init(gameMode: String? = nil, gameTime: Double? = nil, mapNumber: Int? = nil) {
        self.gameMode = gameMode
        self.gameTime = gameTime
        self.mapNumber = mapNumber
    }

    public var isTFT: Bool {
        if let gameMode, gameMode.caseInsensitiveCompare("TFT") == .orderedSame {
            return true
        }
        return mapNumber == 22
    }
}

public enum LCUError: Error, LocalizedError, Sendable {
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .httpStatus(let status):
            return "LCU request failed with HTTP status \(status)."
        }
    }
}

// MARK: - LCU client

public struct LCUClient: Sendable {
    public let lockfile: Lockfile
    public let transport: any HTTPTransport

    public init(lockfile: Lockfile, transport: any HTTPTransport = URLSessionTransport()) {
        self.lockfile = lockfile
        self.transport = transport
    }

    public static func current(transport: any HTTPTransport = URLSessionTransport()) -> LCUClient? {
        guard let lockfile = Lockfile.current() else { return nil }
        return LCUClient(lockfile: lockfile, transport: transport)
    }

    private func request(path: String) async throws -> Data {
        let urlString = lockfile.baseURL.absoluteString + path
        guard let url = URL(string: urlString) else {
            throw HTTPTransportError.invalidResponse
        }
        let response = try await transport.get(
            url,
            headers: [
                "Authorization": lockfile.authorizationHeader,
                "Accept": "application/json"
            ]
        )
        guard response.isSuccess else {
            throw LCUError.httpStatus(response.statusCode)
        }
        return response.body
    }

    public func gameflowPhase() async throws -> GameflowPhase {
        let data = try await request(path: "/lol-gameflow/v1/gameflow-phase")
        let raw = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: CharacterSet(charactersIn: "\" \n\r\t")) ?? ""
        return GameflowPhase(raw: raw)
    }

    public func session() async throws -> LCUSession? {
        let data = try await request(path: "/lol-gameflow/v1/session")
        return try LCUSession.parse(data)
    }

    public func isTFTInProgress() async throws -> Bool {
        let phase = try await gameflowPhase()
        guard phase == .inProgress else { return false }
        guard let session = try await session() else { return false }
        return session.isTFT
    }

    public func tftEndOfGameStats(puuid: String? = nil) async throws -> TFTEoGStats? {
        let data = try await request(path: "/lol-end-of-game/v1/tft-eog-stats")
        return try TFTEoGStats.parse(data: data, puuid: puuid)
    }

    /// Port 2999 fallback used to confirm a live TFT game and read `gameTime`.
    public func liveClientGameStats(port: Int = 2999) async -> LiveClientGameStats? {
        await Self.fetchLiveClientStats(transport: transport, port: port)
    }

    public static func fetchLiveClientStats(
        transport: any HTTPTransport = URLSessionTransport(),
        port: Int = 2999
    ) async -> LiveClientGameStats? {
        guard let url = URL(string: "https://127.0.0.1:\(port)/liveclientdata/gamestats") else {
            return nil
        }
        do {
            let response = try await transport.get(url, headers: ["Accept": "application/json"])
            guard response.isSuccess else { return nil }
            return try JSONDecoder().decode(LiveClientGameStats.self, from: response.body)
        } catch {
            return nil
        }
    }
}
