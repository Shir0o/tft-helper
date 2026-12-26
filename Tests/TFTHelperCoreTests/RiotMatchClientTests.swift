import XCTest
@testable import TFTHelperCore

private final class RiotMockTransport: HTTPTransport, @unchecked Sendable {
    var responses: [String: HTTPResponse] = [:]
    var requests: [(url: URL, headers: [String: String])] = []

    func get(_ url: URL, headers: [String: String]) async throws -> HTTPResponse {
        requests.append((url, headers))
        if let response = responses[url.path] {
            return response
        }
        return HTTPResponse(statusCode: 404, body: Data())
    }

    func setJSON(_ path: String, _ object: Any, status: Int = 200, headers: [String: String] = [:]) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        responses[path] = HTTPResponse(statusCode: status, headers: headers, body: data)
    }
}

final class RiotMatchClientTests: XCTestCase {
    private let matchJSON: [String: Any] = [
        "metadata": [
            "match_id": "NA1_123",
            "participants": ["puuid-me"]
        ],
        "info": [
            "game_datetime": 1_700_000_000_000,
            "game_length": 1900.5,
            "tft_set_number": 19,
            "tft_game_type": "standard",
            "participants": [
                [
                    "puuid": "puuid-me",
                    "placement": 3,
                    "last_round": 28,
                    "time_eliminated": 1900.5,
                    "level": 8,
                    "augments": ["TFT_Augment_Example"],
                    "traits": [
                        [
                            "name": "K/DA",
                            "num_units": 5,
                            "tier_current": 2,
                            "tier_total": 3
                        ]
                    ],
                    "units": [
                        [
                            "character_id": "TFT19_Leona",
                            "tier": 2,
                            "itemNames": ["Deathblade", "Infinity Edge"]
                        ],
                        [
                            "character_id": "TFT19_Sona",
                            "tier": 1,
                            "item_names": ["Blue Buff"]
                        ]
                    ]
                ]
            ]
        ]
    ]

    func testDecodesTFTMatchDTOAndEnrichesSidecar() async throws {
        let transport = RiotMockTransport()
        try transport.setJSON("/tft/match/v1/matches/NA1_123", matchJSON)
        let client = RiotMatchClient(apiKey: "RGAPI-test-key", routingRegion: "americas", transport: transport)

        let dto = try await client.match(matchId: "NA1_123")
        XCTAssertEqual(dto.metadata.matchId, "NA1_123")
        XCTAssertEqual(dto.info.tftSetNumber, 19)
        XCTAssertEqual(dto.info.tftGameType, "standard")
        XCTAssertEqual(dto.info.participants.count, 1)
        let participant = try XCTUnwrap(dto.info.participants.first)
        XCTAssertEqual(participant.puuid, "puuid-me")
        XCTAssertEqual(participant.placement, 3)
        XCTAssertEqual(participant.lastRound, 28)
        XCTAssertEqual(participant.timeEliminated, 1900.5)
        XCTAssertEqual(participant.units?.count, 2)
        XCTAssertEqual(participant.units?.first?.itemNames, ["Deathblade", "Infinity Edge"])
        XCTAssertEqual(participant.units?.last?.itemNames, ["Blue Buff"])

        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.url.host, "americas.api.riotgames.com")
        XCTAssertEqual(request.url.path, "/tft/match/v1/matches/NA1_123")
        XCTAssertEqual(request.headers["X-Riot-Token"], "RGAPI-test-key")

        let sidecar = Sidecar(matchId: "local-match", startedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let enriched = try await client.enrich(sidecar: sidecar, puuid: "puuid-me", matchId: "NA1_123")
        XCTAssertEqual(enriched.placement, 3)
        let summary = try XCTUnwrap(enriched.riotMatchSummary)
        XCTAssertEqual(summary.finalBoard.count, 2)
        XCTAssertEqual(summary.finalBoard.first?.characterId, "TFT19_Leona")
        XCTAssertEqual(summary.finalBoard.first?.tier, 2)
        XCTAssertEqual(summary.finalBoard.first?.items.count, 2)
        XCTAssertEqual(summary.items, ["Deathblade", "Infinity Edge", "Blue Buff"])
        XCTAssertEqual(summary.traits.first?.name, "K/DA")
        XCTAssertEqual(summary.traits.first?.numUnits, 5)
        XCTAssertEqual(summary.traits.first?.tierCurrent, 2)
        XCTAssertEqual(summary.lastRound, 28)
        XCTAssertEqual(summary.timeEliminated, 1900.5)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try String(data: encoder.encode(enriched), encoding: .utf8) ?? ""
        XCTAssertFalse(encoded.lowercased().contains("augment"))
        XCTAssertFalse(encoded.lowercased().contains("winrate"))
    }

    func testMatchIDsAndSummaryForMatchID() async throws {
        let transport = RiotMockTransport()
        try transport.setJSON("/tft/match/v1/matches/by-puuid/puuid-me/ids", ["NA1_123", "NA1_124"])
        try transport.setJSON("/tft/match/v1/matches/NA1_123", matchJSON)
        let client = RiotMatchClient(apiKey: "key", routingRegion: "asia", transport: transport)

        let ids = try await client.matchIDs(puuid: "puuid-me", start: 0, count: 5)
        XCTAssertEqual(ids, ["NA1_123", "NA1_124"])
        let firstRequest = try XCTUnwrap(transport.requests.first)
        XCTAssertTrue(firstRequest.url.absoluteString.contains("count=5"))
        XCTAssertTrue(firstRequest.url.absoluteString.contains("start=0"))

        let result = try await client.summary(forMatchID: "NA1_123", puuid: "puuid-me")
        XCTAssertEqual(result.placement, 3)
        XCTAssertEqual(result.summary?.lastRound, 28)
    }

    func testEnrichWithoutExplicitMatchIDUsesLatestAndHandlesErrors() async throws {
        let transport = RiotMockTransport()
        try transport.setJSON("/tft/match/v1/matches/by-puuid/puuid-me/ids", ["NA1_123"])
        try transport.setJSON("/tft/match/v1/matches/NA1_123", matchJSON)
        let client = RiotMatchClient(apiKey: "key", routingRegion: "europe", transport: transport)
        let sidecar = Sidecar(matchId: "local", startedAt: Date())
        let enriched = try await client.enrich(sidecar: sidecar, puuid: "puuid-me")
        XCTAssertEqual(enriched.placement, 3)
        XCTAssertNotNil(enriched.riotMatchSummary)

        let failing = RiotMockTransport()
        try failing.setJSON(
            "/tft/match/v1/matches/NA1_123",
            ["status": ["message": "rate limited"]],
            status: 429,
            headers: ["Retry-After": "12"]
        )
        let failingClient = RiotMatchClient(apiKey: "key", transport: failing)
        do {
            _ = try await failingClient.match(matchId: "NA1_123")
            XCTFail("Expected RiotAPIError")
        } catch let error as RiotAPIError {
            if case .httpStatus(let status, let retryAfter) = error {
                XCTAssertEqual(status, 429)
                XCTAssertEqual(retryAfter, 12)
            } else {
                XCTFail("Unexpected error \(error)")
            }
        }
    }

    func testSummaryValidationRejectsOutOfRangePlacement() {
        let participant = RiotMatchParticipant(puuid: "me", placement: 9, lastRound: 1, timeEliminated: 10)
        let summary = RiotMatchClient.summary(from: participant)
        XCTAssertEqual(summary.lastRound, 1)
        XCTAssertEqual(summary.timeEliminated, 10)
        XCTAssertEqual(summary.finalBoard.count, 0)
    }
}
