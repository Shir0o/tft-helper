import XCTest
@testable import TFTHelperCore

private final class MockTransport: HTTPTransport, @unchecked Sendable {
    var responses: [String: HTTPResponse] = [:]
    var errors: [String: Error] = [:]
    var requests: [(url: URL, headers: [String: String])] = []

    func get(_ url: URL, headers: [String: String]) async throws -> HTTPResponse {
        requests.append((url, headers))
        if let error = errors[url.path] {
            throw error
        }
        if let response = responses[url.path] {
            return response
        }
        return HTTPResponse(statusCode: 404, body: Data())
    }

    func setJSON(_ path: String, _ object: Any, status: Int = 200) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        responses[path] = HTTPResponse(statusCode: status, body: data)
    }

    func setRaw(_ path: String, _ text: String, status: Int = 200) {
        responses[path] = HTTPResponse(statusCode: status, body: Data(text.utf8))
    }
}

final class LCUClientTests: XCTestCase {
    func testLockfileParserAndAuthHeader() throws {
        let raw = "LeagueClient:12345:54321:secret-pass:https"
        let lockfile = try XCTUnwrap(Lockfile(rawValue: raw))
        XCTAssertEqual(lockfile.processName, "LeagueClient")
        XCTAssertEqual(lockfile.pid, 12345)
        XCTAssertEqual(lockfile.port, 54321)
        XCTAssertEqual(lockfile.password, "secret-pass")
        XCTAssertEqual(lockfile.scheme, "https")
        XCTAssertEqual(lockfile.baseURL.absoluteString, "https://127.0.0.1:54321")
        let expected = "Basic " + Data("riot:secret-pass".utf8).base64EncodedString()
        XCTAssertEqual(lockfile.authorizationHeader, expected)

        XCTAssertNil(Lockfile(rawValue: "bad"))
        XCTAssertNil(Lockfile(rawValue: "LeagueClient:123:0:pass:https"))
        XCTAssertNil(Lockfile(rawValue: "LeagueClient:123:1234::https"))
        XCTAssertNil(Lockfile(rawValue: ""))
    }

    func testGameflowPhaseSessionAndEoGStats() async throws {
        let lockfile = try XCTUnwrap(Lockfile(rawValue: "LeagueClient:1:2999:pw:https"))
        let transport = MockTransport()
        transport.setRaw("/lol-gameflow/v1/gameflow-phase", "\"InProgress\"")
        try transport.setJSON("/lol-gameflow/v1/session", [
            "gameData": [
                "gameId": 987654321,
                "gameMode": "TFT",
                "queue": ["id": 1100, "name": "Normal (TFT)", "gameMode": "TFT"]
            ]
        ])
        try transport.setJSON("/lol-end-of-game/v1/tft-eog-stats", [
            "gameId": 987654321,
            "placement": 3,
            "puuid": "puuid-1"
        ])

        let client = LCUClient(lockfile: lockfile, transport: transport)
        let phase = try await client.gameflowPhase()
        XCTAssertEqual(phase, .inProgress)

        let session = try await client.session()
        XCTAssertEqual(session?.gameId, 987654321)
        XCTAssertEqual(session?.gameMode, "TFT")
        XCTAssertEqual(session?.queueId, 1100)
        XCTAssertEqual(session?.isTFT, true)
        let inProgress = try await client.isTFTInProgress()
        XCTAssertEqual(inProgress, true)

        let stats = try await client.tftEndOfGameStats(puuid: "puuid-1")
        XCTAssertEqual(stats?.placement, 3)
        XCTAssertEqual(stats?.normalizedPlacement, 3)
        XCTAssertEqual(stats?.gameId, 987654321)
        XCTAssertEqual(stats?.puuid, "puuid-1")

        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.url.path, "/lol-gameflow/v1/gameflow-phase")
        XCTAssertEqual(request.headers["Authorization"], lockfile.authorizationHeader)
    }

    func testSessionRejectsNonTFTGameMode() async throws {
        let lockfile = try XCTUnwrap(Lockfile(rawValue: "LeagueClient:1:2999:pw:https"))
        let transport = MockTransport()
        transport.setRaw("/lol-gameflow/v1/gameflow-phase", "\"InProgress\"")
        try transport.setJSON("/lol-gameflow/v1/session", [
            "gameData": [
                "gameId": 42,
                "gameMode": "CLASSIC",
                "queue": ["id": 420, "name": "Ranked Solo", "gameMode": "CLASSIC"]
            ]
        ])
        let client = LCUClient(lockfile: lockfile, transport: transport)
        let session = try await client.session()
        XCTAssertEqual(session?.isTFT, false)
        let inProgress = try await client.isTFTInProgress()
        XCTAssertEqual(inProgress, false)
    }

    func testEoGStatsArrayShapeAndInvalidPlacement() async throws {
        let lockfile = try XCTUnwrap(Lockfile(rawValue: "LeagueClient:1:2999:pw:https"))
        let transport = MockTransport()
        try transport.setJSON("/lol-end-of-game/v1/tft-eog-stats", [
            "gameId": 555,
            "stats": [
                ["puuid": "other", "placement": 8],
                ["puuid": "me", "placement": 1]
            ]
        ])
        let client = LCUClient(lockfile: lockfile, transport: transport)
        let stats = try await client.tftEndOfGameStats(puuid: "me")
        XCTAssertEqual(stats?.placement, 1)
        XCTAssertEqual(stats?.normalizedPlacement, 1)
        XCTAssertEqual(stats?.gameId, 555)

        let invalid = TFTEoGStats(gameId: 1, placement: 9, puuid: "me")
        XCTAssertNil(invalid.normalizedPlacement)
    }

    func testLiveClientGameStatsFallback() async throws {
        let lockfile = try XCTUnwrap(Lockfile(rawValue: "LeagueClient:1:2999:pw:https"))
        let transport = MockTransport()
        try transport.setJSON("/liveclientdata/gamestats", [
            "gameMode": "TFT",
            "gameTime": 123.5,
            "mapNumber": 22
        ])
        let client = LCUClient(lockfile: lockfile, transport: transport)
        let stats = await client.liveClientGameStats()
        XCTAssertEqual(stats?.gameMode, "TFT")
        XCTAssertEqual(stats?.gameTime ?? 0, 123.5, accuracy: 0.001)
        XCTAssertEqual(stats?.mapNumber, 22)
        XCTAssertEqual(stats?.isTFT, true)

        let request = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(request.url.host, "127.0.0.1")
        XCTAssertEqual(request.url.port, 2999)
        XCTAssertEqual(request.url.path, "/liveclientdata/gamestats")
    }

    func testHTTPFailureThrowsLCUError() async throws {
        let lockfile = try XCTUnwrap(Lockfile(rawValue: "LeagueClient:1:2999:pw:https"))
        let transport = MockTransport()
        transport.setRaw("/lol-gameflow/v1/gameflow-phase", "nope", status: 500)
        let client = LCUClient(lockfile: lockfile, transport: transport)
        do {
            _ = try await client.gameflowPhase()
            XCTFail("Expected error")
        } catch {
            XCTAssertTrue(error is LCUError)
        }
    }
}
