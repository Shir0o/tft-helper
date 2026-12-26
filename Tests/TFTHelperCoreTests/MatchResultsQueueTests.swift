import Foundation
import XCTest
@testable import TFTHelperCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor
final class MatchResultsQueueTests: XCTestCase {
    /// Stands in for the app, with a clock that moves only when told to.
    @MainActor
    private final class App {
        var gameRunning = false
        var time = RiotSample.start.addingTimeInterval(40 * 60)
        var credentials: Result<RiotCredentials, RiotLookupError> = .success(RiotSample.credentials())
        var recordings: [Sidecar] = []
        var saved: [(placement: Int?, ids: [String])] = []
        var saveError: Error?
        var statuses: [String: MatchResultsQueue.Status] = [:]
        var credentialReads = 0
        let transport: FakeTransport
        private(set) var queue: MatchResultsQueue!

        init(_ recordings: [Sidecar] = [RiotSample.recording("a", game: "g")], answer: @escaping FakeTransport.Answer) {
            self.recordings = recordings
            transport = FakeTransport(answer)
            queue = MatchResultsQueue(transport: transport, host: .init(
                mayRequest: { [unowned self] in !gameRunning },
                credentials: { [unowned self] in
                    credentialReads += 1
                    return try credentials.get()
                },
                recordings: { [unowned self] in self.recordings },
                save: { [unowned self] match, ids in
                    if let saveError { throw saveError }
                    saved.append((match.summary.placement, ids))
                },
                statusesChanged: { [unowned self] in statuses = $0 },
                now: { [unowned self] in MainActor.assumeIsolated { time } },
                sleep: { [unowned self] seconds in try await self.sleep(seconds) }
            ))
        }

        private func sleep(_ seconds: TimeInterval) async throws {
            let end = time.addingTimeInterval(seconds)
            while time < end {
                try Task.checkCancellation()
                try await Task.sleep(nanoseconds: 200_000)
            }
        }

        /// Waits for everything that can happen without the clock.
        func settle() async {
            await wait { !self.queue.isBusy }
            // For work that should not have happened to show itself.
            try? await Task.sleep(nanoseconds: 5_000_000)
        }

        func wait(until condition: () -> Bool) async {
            for _ in 0..<10_000 where !condition() {
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
        }

        func advance(_ seconds: TimeInterval) async {
            time += seconds
            await settle()
        }

        func startGame() {
            gameRunning = true
            queue.setBlocked(true)
        }

        func quitGame() {
            gameRunning = false
            queue.setBlocked(false)
        }
    }

    private let found = RiotSample.server([("TW2_1", RiotSample.match())])
    private let nothing = RiotSample.server([])

    // MARK: - While a game runs

    func testNothingIsRequestedWhileAGameRuns() async {
        let app = App(answer: found)
        app.startGame()
        app.queue.recordingSaved(gameKey: "g")
        app.queue.fetchNow(gameKey: "g")
        for _ in 0..<5 { await app.advance(3600) }
        XCTAssertTrue(app.transport.requests.isEmpty)
        XCTAssertEqual(app.credentialReads, 0)
        XCTAssertEqual(app.statuses["g"], .waiting(nil))

        app.quitGame()
        await app.settle()
        XCTAssertTrue(app.transport.requests.isEmpty, "waits a little after the game")
        await app.advance(60)
        XCTAssertEqual(app.saved.map(\.placement), [4])
        XCTAssertNil(app.statuses["g"])
    }

    /// Even if the app was never told that the game had started.
    func testEveryRequestChecksForAGameItself() async {
        let app = App(answer: nothing)
        app.gameRunning = true
        app.queue.recordingSaved(gameKey: "g")
        app.queue.fetchNow(gameKey: "g")
        for _ in 0..<10 { await app.advance(60) }
        XCTAssertTrue(app.transport.requests.isEmpty)

        // The game starts between two requests of one lookup.
        app.gameRunning = false
        let server = nothing
        app.transport.setAnswer { request in
            await MainActor.run { app.gameRunning = true }
            return try await server(request)
        }
        await app.advance(60)
        XCTAssertEqual(app.transport.requests.count, 1)
        for _ in 0..<10 { await app.advance(60) }
        XCTAssertEqual(app.transport.requests.count, 1)
    }

    func testAGameThatStartsCancelsTheRequestAndTheLookupResumesLater() async {
        let app = App { _ in
            try await Task.sleep(nanoseconds: 60_000_000_000)
            return HTTPResponse(status: 500)
        }
        app.queue.fetchNow(gameKey: "g")
        await app.wait { !app.transport.requests.isEmpty }
        XCTAssertEqual(app.transport.requests.count, 1)
        XCTAssertEqual(app.statuses["g"], .loading)

        app.startGame()
        XCTAssertEqual(app.statuses["g"], .waiting(nil))
        app.transport.setAnswer(found)
        for _ in 0..<5 { await app.advance(3600) }
        XCTAssertEqual(app.transport.requests.count, 1)
        XCTAssertTrue(app.saved.isEmpty)

        app.quitGame()
        await app.advance(60)
        XCTAssertEqual(app.saved.count, 1)
        XCTAssertEqual(app.transport.maxConcurrent, 1)
    }

    func testQuicklyRestartedGameDoesNotStopTheQueue() async {
        let app = App(answer: found)
        app.queue.fetchNow(gameKey: "g")
        await Task.yield()
        app.startGame()
        app.quitGame()
        app.startGame()
        app.quitGame()
        await app.advance(60)
        XCTAssertEqual(app.saved.count, 1)
        XCTAssertEqual(app.transport.maxConcurrent, 1)
    }

    // MARK: - Automatic tries

    func testRetriesWithGrowingDelaysThenGivesUp() async {
        XCTAssertEqual(MatchResultsQueue.retryDelays, MatchResultsQueue.retryDelays.sorted())
        let app = App(answer: nothing)
        app.queue.recordingSaved(gameKey: "g")
        var lookups = 0
        for delay in MatchResultsQueue.retryDelays {
            await app.advance(delay - 1)
            XCTAssertEqual(app.transport.requests.count, lookups == 0 ? 0 : lookups + 1)
            await app.advance(1)
            lookups += 1
            // One for the account the first time, then one list each.
            XCTAssertEqual(app.transport.requests.count, lookups + 1)
        }
        XCTAssertEqual(app.statuses["g"], .failed(.noMatch))
        for _ in 0..<5 { await app.advance(3600) }
        XCTAssertEqual(app.transport.requests.count, lookups + 1)
    }

    func testFindsAResultThatAppearsLate() async {
        let app = App(answer: nothing)
        app.queue.recordingSaved(gameKey: "g")
        await app.advance(60)
        XCTAssertEqual(app.statuses["g"], .waiting(.noMatch))
        app.transport.setAnswer(found)
        await app.advance(180)
        XCTAssertEqual(app.saved.map(\.placement), [4])
    }

    /// The user went straight into another game, and only the older match is out.
    func testDoesNotTakeThePreviousMatch() async {
        let app = App(
            [RiotSample.recording("b", game: "g", minutes: 24...50)],
            answer: RiotSample.server([("TW2_1", RiotSample.match(minutes: 45, outAfter: 21))])
        )
        app.queue.fetchNow(gameKey: "g")
        await app.settle()
        XCTAssertTrue(app.saved.isEmpty)
        XCTAssertEqual(app.statuses["g"], .failed(.noMatch))
    }

    func testRequestsPerGameAreCapped() async {
        // Many matches, none of which fits and none of which can be kept.
        let app = App { request in
            let url = request.url!.absoluteString
            if url.contains("/riot/account/") {
                return HTTPResponse(status: 200, body: Data(#"{"puuid":"own-puuid"}"#.utf8))
            }
            if url.contains("/by-puuid/") {
                return HTTPResponse(status: 200, body: try JSONEncoder().encode((0..<20).map { "TW2_\($0)" }))
            }
            return HTTPResponse(status: 404)
        }
        app.queue.recordingSaved(gameKey: "g")
        for _ in 0..<10 { await app.advance(3600) }
        XCTAssertEqual(app.transport.requests.count, MatchResultsQueue.automaticRequestLimit)
        app.queue.fetchNow(gameKey: "g")
        await app.settle()
        XCTAssertLessThanOrEqual(
            app.transport.requests.count,
            MatchResultsQueue.automaticRequestLimit + MatchResultsQueue.manualRequestLimit
        )
        XCTAssertEqual(app.transport.maxConcurrent, 1)
    }

    func testDeletedRecordingIsNotLookedUp() async {
        let app = App(answer: found)
        app.queue.recordingSaved(gameKey: "g")
        app.recordings = []
        await app.advance(60)
        XCTAssertTrue(app.transport.requests.isEmpty)
        XCTAssertNil(app.statuses["g"])
    }

    // MARK: - Saving

    func testAllFilesOfAGameGetTheSameMatch() async {
        let app = App([
            RiotSample.recording("a", game: "g", minutes: 1...10),
            RiotSample.recording("b", game: "g", minutes: 11...31),
            RiotSample.recording("c", game: "other", minutes: 100...130)
        ], answer: found)
        app.queue.recordingSaved(gameKey: "g")
        app.queue.recordingSaved(gameKey: "g")
        await app.advance(60)
        XCTAssertEqual(app.saved.count, 1)
        XCTAssertEqual(app.saved.first?.ids, ["a", "b"])
    }

    func testSaveFailureIsReported() async {
        let app = App(answer: found)
        app.saveError = CocoaError(.fileWriteOutOfSpace)
        app.queue.fetchNow(gameKey: "g")
        await app.settle()
        XCTAssertEqual(app.statuses["g"], .failed(.saveFailed))
    }

    // MARK: - Failures

    func testBadKeyStopsEverythingAfterOneRequest() async {
        for status in [401, 403] {
            let app = App([RiotSample.recording("a", game: "g"), RiotSample.recording("b", game: "h")]) { _ in
                HTTPResponse(status: status, body: Data("SECRET-key-123".utf8))
            }
            app.queue.recordingSaved(gameKey: "g")
            app.queue.recordingSaved(gameKey: "h")
            for _ in 0..<5 { await app.advance(3600) }
            XCTAssertEqual(app.transport.requests.count, 1)
            XCTAssertEqual(app.statuses["g"], .failed(.invalidKey))
            XCTAssertEqual(app.statuses["h"], .failed(.invalidKey))
        }
    }

    func testUnknownRiotIDIsNotRetried() async {
        let app = App { _ in HTTPResponse(status: 404) }
        app.queue.recordingSaved(gameKey: "g")
        for _ in 0..<5 { await app.advance(3600) }
        XCTAssertEqual(app.transport.requests.count, 1)
        XCTAssertEqual(app.statuses["g"], .failed(.accountNotFound))
    }

    func testRateLimitIsRespectedByTheButtonAndTheRetries() async {
        let app = App { _ in HTTPResponse(status: 429, retryAfter: "1000") }
        let until = app.time.addingTimeInterval(60 + 1000)
        app.queue.recordingSaved(gameKey: "g")
        await app.advance(60)
        XCTAssertEqual(app.statuses["g"], .waiting(.rateLimited(until: until)))

        app.transport.setAnswer(found)
        await app.advance(500)
        app.queue.fetchNow(gameKey: "g")
        await app.settle()
        XCTAssertEqual(app.transport.requests.count, 1, "no request before Retry-After is over")
        XCTAssertEqual(app.statuses["g"], .waiting(.rateLimited(until: until)))
        await app.advance(499)
        XCTAssertEqual(app.transport.requests.count, 1)
        await app.advance(1)
        XCTAssertEqual(app.saved.count, 1)
    }

    func testRateLimitWithoutAUsableHeaderStillWaits() async {
        for header in [nil, "soon", "-5"] {
            let app = App { _ in HTTPResponse(status: 429, retryAfter: header) }
            app.queue.fetchNow(gameKey: "g")
            await app.settle()
            XCTAssertEqual(app.statuses["g"], .failed(.rateLimited(until: app.time.addingTimeInterval(120))))
            app.queue.fetchNow(gameKey: "g")
            await app.settle()
            XCTAssertEqual(app.transport.requests.count, 1)
        }
    }

    func testOfflineServerErrorsAndNonsense() async {
        let cases: [(RiotLookupError, FakeTransport.Answer)] = [
            (.offline, { _ in throw URLError(.notConnectedToInternet) }),
            (.serverError, { _ in HTTPResponse(status: 503) }),
            (.unexpectedResponse, { _ in HTTPResponse(status: 302) }),
            (.unexpectedResponse, { _ in HTTPResponse(status: 200, body: Data("<html>".utf8)) }),
            (.unexpectedResponse, RiotSample.server([("TW2_1", Data("{}".utf8))]))
        ]
        for (expected, answer) in cases {
            let app = App(answer: answer)
            app.queue.fetchNow(gameKey: "g")
            await app.settle()
            XCTAssertEqual(app.statuses["g"], .failed(expected))
            app.queue.recordingSaved(gameKey: "g")
            await app.advance(60)
            XCTAssertEqual(app.statuses["g"], .waiting(expected))
        }
    }

    // MARK: - Account changes

    func testPlayerIDIsReusedOnlyForTheSameKeyIDAndRegion() async {
        let app = App(answer: found)
        func accountRequests() -> Int { app.transport.urls.filter { $0.contains("/riot/account/") }.count }
        func fetch() async {
            app.queue.fetchNow(gameKey: "g")
            await app.settle()
        }
        await fetch()
        await fetch()
        XCTAssertEqual(accountRequests(), 1)
        let changes = [
            RiotSample.credentials(key: "other"),
            RiotSample.credentials(id: "other#TW2", key: "other"),
            RiotSample.credentials(id: "other#TW2", region: .japan, key: "other")
        ]
        for (index, credentials) in changes.enumerated() {
            app.credentials = .success(credentials)
            await fetch()
            XCTAssertEqual(accountRequests(), index + 2)
        }
        XCTAssertEqual(app.saved.count, 5)
    }

    func testResetDropsEverything() async {
        let app = App(answer: found)
        app.queue.recordingSaved(gameKey: "g")
        app.queue.reset()
        for _ in 0..<3 { await app.advance(3600) }
        XCTAssertTrue(app.transport.requests.isEmpty)
        XCTAssertTrue(app.statuses.isEmpty)
    }

    func testMissingSettingsMakeNoRequest() async {
        for reason in [RiotLookupError.notConfigured, .missingKey, .keyUnreadable] {
            let app = App(answer: found)
            app.credentials = .failure(reason)
            app.queue.fetchNow(gameKey: "g")
            await app.settle()
            XCTAssertTrue(app.transport.requests.isEmpty)
            XCTAssertEqual(app.statuses["g"], .failed(reason))
        }
    }

    func testMatchesAreFetchedOnlyOnce() async {
        // Another match of the same evening, long over.
        let app = App(answer: RiotSample.server([("TW2_0", RiotSample.match(startMinute: -60, minutes: 35, outAfter: 30))]))
        app.queue.recordingSaved(gameKey: "g")
        for _ in 0..<5 { await app.advance(3600) }
        XCTAssertEqual(app.transport.urls.filter { $0.hasSuffix("/TW2_0") }.count, 1)
        XCTAssertEqual(app.statuses["g"], .failed(.noMatch))
    }
}
