import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Errors

/// Why a result couldn't be added. Carries nothing from the request or the
/// response, so neither the key nor another player's data can end up in it.
public enum RiotLookupError: Error, Hashable, Sendable {
    case notConfigured
    case missingKey
    case keyUnreadable
    case invalidKey
    case accountNotFound
    case rateLimited(until: Date)
    case noMatch
    case offline
    case serverError
    case unexpectedResponse
    case saveFailed

    /// Whether the same request may well succeed later.
    public var isTemporary: Bool {
        switch self {
        case .rateLimited, .noMatch, .offline, .serverError, .unexpectedResponse: return true
        case .notConfigured, .missingKey, .keyUnreadable, .invalidKey, .accountNotFound, .saveFailed: return false
        }
    }

    public var message: String {
        switch self {
        case .notConfigured: return "請先到設定填寫 Riot ID。"
        case .missingKey: return "請先到設定輸入 API 金鑰。"
        case .keyUnreadable: return "無法從鑰匙圈讀取 API 金鑰。請允許存取，或到設定重新輸入。"
        case .invalidKey: return "API 金鑰無效或已過期，請到設定更新。"
        case .accountNotFound: return "找不到這個 Riot ID，請到設定檢查名稱和標籤。"
        case .rateLimited(let until): return "查詢次數已達 Riot 的上限，請在 \(Self.clock(until)) 之後再試。"
        case .noMatch: return "還找不到這場的聯盟戰棋戰績。整場結束後要過一會兒才查得到。"
        case .offline: return "無法連線到 Riot，請檢查網路。"
        case .serverError: return "Riot 的服務暫時無法使用，請稍後再試。"
        case .unexpectedResponse: return "看不懂 Riot 傳回的資料，請稍後再試。"
        case .saveFailed: return "查到戰績了，但無法儲存。請檢查磁碟空間。"
        }
    }

    private static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        // Rounded up, so the time shown is never too early.
        return formatter.string(from: date.addingTimeInterval(59))
    }
}

// MARK: - Transport

public struct HTTPResponse: Sendable {
    public let status: Int
    public let retryAfter: String?
    public let body: Data

    public init(status: Int, retryAfter: String? = nil, body: Data = Data()) {
        self.status = status
        self.retryAfter = retryAfter
        self.body = body
    }
}

/// The only way out to the network, so tests can run without one.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

/// Keeps no cookies or cache, and never follows a redirect, because that would
/// send the key to another address.
public final class URLSessionTransport: HTTPTransport {
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        let (body, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return HTTPResponse(
            status: http.statusCode,
            retryAfter: http.value(forHTTPHeaderField: "Retry-After"),
            body: body
        )
    }
}

// MARK: - Requests

/// The three requests this app can make. There are no others.
enum RiotEndpoint: Equatable {
    case account(RiotID)
    case matchIDs(puuid: String, from: Date, to: Date)
    case match(id: String)

    static let matchIDCount = 20

    func request(for credentials: RiotCredentials) -> URLRequest? {
        let cluster: String
        let path: String
        switch self {
        case .account(let riotID):
            cluster = credentials.region.accountCluster
            path = "/riot/account/v1/accounts/by-riot-id/\(Self.escape(riotID.gameName))/\(Self.escape(riotID.tagLine))"
        case .matchIDs(let puuid, let from, let to):
            cluster = credentials.region.matchCluster
            let start = Int(from.timeIntervalSince1970.rounded(.down))
            let end = Int(to.timeIntervalSince1970.rounded(.up))
            path = "/tft/match/v1/matches/by-puuid/\(Self.escape(puuid))/ids"
                + "?startTime=\(start)&endTime=\(end)&count=\(Self.matchIDCount)"
        case .match(let id):
            cluster = credentials.region.matchCluster
            path = "/tft/match/v1/matches/\(Self.escape(id))"
        }
        guard let url = URL(string: "https://\(cluster).api.riotgames.com\(path)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue(credentials.apiKey, forHTTPHeaderField: "X-Riot-Token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private static func escape(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_~.")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }
}

// MARK: - Client

/// How many requests one game may still use.
@MainActor
final class RequestBudget {
    private(set) var remaining: Int

    init(_ limit: Int) {
        remaining = limit
    }

    fileprivate func spend() -> Bool {
        guard remaining > 0 else { return false }
        remaining -= 1
        return true
    }
}

/// Sends requests one at a time, and none at all while `mayRequest` says no
/// or Riot has asked to wait.
@MainActor
final class RiotClient {
    /// Reasons to stop that aren't the player's problem and aren't shown.
    enum Refusal: Error {
        case notNow, budgetSpent, notFound, badRequest
    }

    /// Used when Riot says to slow down but not for how long.
    static let defaultRetryAfter: TimeInterval = 120

    private let transport: any HTTPTransport
    private let mayRequest: @MainActor () -> Bool
    private let now: () -> Date
    private var waitUntil: Date?

    init(transport: any HTTPTransport, mayRequest: @escaping @MainActor () -> Bool, now: @escaping () -> Date) {
        self.transport = transport
        self.mayRequest = mayRequest
        self.now = now
    }

    /// The limit belongs to the key, so a new key starts afresh.
    func forgetRateLimit() {
        waitUntil = nil
    }

    func get(_ endpoint: RiotEndpoint, credentials: RiotCredentials, budget: RequestBudget) async throws -> Data {
        try Task.checkCancellation()
        // Asked again before every single request, not once per lookup.
        guard mayRequest() else { throw Refusal.notNow }
        try Task.checkCancellation()
        if let waitUntil, waitUntil > now() { throw RiotLookupError.rateLimited(until: waitUntil) }
        guard let request = endpoint.request(for: credentials) else { throw RiotLookupError.unexpectedResponse }
        guard budget.spend() else { throw Refusal.budgetSpent }

        let response: HTTPResponse
        do {
            response = try await transport.send(request)
        } catch {
            // The error itself can hold the address, so it is not passed on.
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            throw RiotLookupError.offline
        }
        try Task.checkCancellation()

        switch response.status {
        case 200: return response.body
        case 400: throw Refusal.badRequest
        case 401, 403: throw RiotLookupError.invalidKey
        case 404: throw Refusal.notFound
        case 429:
            let seconds = response.retryAfter.flatMap { TimeInterval($0) }.flatMap { $0 >= 0 && $0.isFinite ? $0 : nil }
            let until = now().addingTimeInterval(max(1, seconds ?? Self.defaultRetryAfter))
            waitUntil = until
            throw RiotLookupError.rateLimited(until: until)
        case 500...: throw RiotLookupError.serverError
        default: throw RiotLookupError.unexpectedResponse
        }
    }
}
