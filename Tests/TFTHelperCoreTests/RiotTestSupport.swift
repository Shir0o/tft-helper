import Foundation
import XCTest
@testable import TFTHelperCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Answers from a closure and remembers what was asked. No network.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    typealias Answer = @Sendable (URLRequest) async throws -> HTTPResponse

    private let lock = NSLock()
    private var log: [URLRequest] = []
    private var running = 0
    private var mostAtOnce = 0
    private var answer: Answer

    init(_ answer: @escaping Answer) {
        self.answer = answer
    }

    var requests: [URLRequest] { lock.withLock { log } }
    var urls: [String] { requests.compactMap { $0.url?.absoluteString } }
    var maxConcurrent: Int { lock.withLock { mostAtOnce } }

    func setAnswer(_ new: @escaping Answer) {
        lock.withLock { answer = new }
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let answer = lock.withLock {
            log.append(request)
            running += 1
            mostAtOnce = max(mostAtOnce, running)
            return self.answer
        }
        defer { lock.withLock { running -= 1 } }
        return try await answer(request)
    }
}

enum RiotSample {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let puuid = "own-puuid"
    static let key = "SECRET-key-123"

    static func credentials(
        id: String = "玩家 一#TW2", region: RiotRegion = .taiwan, key: String = key
    ) -> RiotCredentials {
        RiotCredentials(riotID: RiotID(id)!, region: region, apiKey: key)!
    }

    static func recording(
        _ id: String, game: String? = nil, minutes: ClosedRange<Double> = 1...31, placement: Int? = nil
    ) -> Sidecar {
        let from = start.addingTimeInterval(minutes.lowerBound * 60)
        let to = start.addingTimeInterval(minutes.upperBound * 60)
        return Sidecar(
            matchId: id, gameId: game, startedAt: from, endedAt: to,
            durationSeconds: to.timeIntervalSince(from), placement: placement
        )
    }

    /// `startMinute` and `minutes` are relative to `start`; the user is out
    /// after `outAfter` minutes.
    static func match(
        startMinute: Double = 0, minutes: Double = 38, outAfter: Double = 30, placement: Int = 4,
        puuid: String? = puuid, creation: Bool = true
    ) -> Data {
        let begin = (start.timeIntervalSince1970 + startMinute * 60) * 1000
        var participants: [[String: Any]] = [[
            "puuid": "someone-else", "riotIdGameName": "別人", "placement": 1, "level": 10, "last_round": 40,
            "time_eliminated": minutes * 60, "traits": [], "units": [["character_id": "TFT19_Zoe", "tier": 3]]
        ]]
        if let puuid {
            participants.append([
                "puuid": puuid, "riotIdGameName": "玩家 一", "placement": placement, "level": 8, "last_round": 26,
                "time_eliminated": outAfter * 60,
                "augments": ["TFT19_Augment_Something"],
                "traits": [
                    ["name": "TFT19_KDA", "num_units": 3, "style": 1, "tier_current": 1, "tier_total": 4],
                    ["name": "TFT19_Jazz", "num_units": 1, "style": 0, "tier_current": 0, "tier_total": 3]
                ],
                "units": [
                    ["character_id": "TFT19_Ahri", "tier": 2, "rarity": 3, "name": "",
                     "itemNames": ["TFT_Item_InfinityEdge"]],
                    ["character_id": "TFT19_Leona", "tier": 1, "rarity": 0, "name": ""]
                ]
            ])
        }
        var info: [String: Any] = [
            "game_datetime": begin + minutes * 60_000, "game_length": minutes * 60, "tft_set_number": 19,
            "participants": participants
        ]
        if creation { info["gameCreation"] = begin }
        let json: [String: Any] = ["metadata": ["match_id": "TW2_1", "participants": ["someone-else"]], "info": info]
        return try! JSONSerialization.data(withJSONObject: json)
    }

    /// A server with the given matches, newest first.
    static func server(_ matches: [(id: String, body: Data)]) -> FakeTransport.Answer {
        { request in
            let url = request.url!.absoluteString
            if url.contains("/riot/account/") {
                return HTTPResponse(status: 200, body: Data(#"{"puuid":"own-puuid","gameName":"x"}"#.utf8))
            }
            if url.contains("/by-puuid/") {
                return HTTPResponse(status: 200, body: try JSONEncoder().encode(matches.map(\.id)))
            }
            guard let match = matches.first(where: { url.hasSuffix("/matches/\($0.id)") }) else {
                return HTTPResponse(status: 404)
            }
            return HTTPResponse(status: 200, body: match.body)
        }
    }
}
