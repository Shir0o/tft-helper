import XCTest
@testable import TFTHelperCore

final class TFTMatchLogTests: XCTestCase {
    private static let opened = "Log file open, 12/27/26 08:00:00\n"
    private static let lobby = line("/Game/Maps/Empty?GameModeName=Frontend19")
    private static let joined = line("203.0.113.5:7134/Mode_Bootstrap/Bootstrap?PlayerKey=secret")
    private static let left = line("/Mode_Bootstrap/Bootstrap?closed")
    private static let noise = "[2026.12.27-16.00.01:000][ 12]LogNet: Welcomed by server\n"

    private static func line(_ map: String) -> String {
        "[2026.12.27-16.00.00:000][  0]LogGlobalStatus: UEngine::Browse Started Browse: \"\(map)\"\n"
    }

    private var folder: URL!
    private var logURL: URL { folder.appendingPathComponent("TFT.log") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func append(_ text: String) throws {
        if !FileManager.default.fileExists(atPath: logURL.path) {
            try Data().write(to: logURL)
        }
        let handle = try FileHandle(forWritingTo: logURL)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    }

    /// As TFT does on every launch.
    private func moveLogAway() throws {
        try FileManager.default.moveItem(at: logURL, to: folder.appendingPathComponent("TFT-backup-\(UUID().uuidString).log"))
    }

    // MARK: - Reader

    func testFollowsMatches() throws {
        var reader = TFTMatchLogReader(url: logURL)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .unknown, "no log yet")
        try append(Self.opened + Self.noise)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .unknown, "nothing useful yet")
        try append(Self.lobby)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .lobby)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .lobby, "nothing new")
        try append(Self.left + Self.joined + Self.noise)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .match(1))
        try append(Self.joined)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .match(1), "reconnecting is the same match")
        try append(Self.left + Self.lobby)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .lobby)
        try append(Self.joined + Self.left + Self.joined)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .match(3))
    }

    func testMatchAlreadyOnIsFound() throws {
        try append(Self.opened + Self.lobby + Self.joined + String(repeating: Self.noise, count: 40_000))
        var reader = TFTMatchLogReader(url: logURL)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .match(1))
    }

    func testNewLogStartsAfresh() throws {
        var reader = TFTMatchLogReader(url: logURL)
        try append(Self.opened + Self.joined)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .match(1))
        try moveLogAway()
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .unknown)
        try append(Self.opened)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .unknown)
        try append(Self.joined)
        XCTAssertEqual(reader.poll(clientStartedAt: nil), .match(2))
    }

    func testLogOfAnEarlierRunIsIgnored() throws {
        try append(Self.opened + Self.joined)
        var reader = TFTMatchLogReader(url: logURL)
        XCTAssertEqual(reader.poll(clientStartedAt: Date().addingTimeInterval(60)), .unknown)
        XCTAssertEqual(reader.poll(clientStartedAt: Date().addingTimeInterval(-60)), .match(1))
    }

    func testLinesCutAtAnyPointAreCountedOnce() {
        let bytes = Data((Self.lobby + Self.joined + Self.left + Self.joined).utf8)
        for size in [1, 2, 7, 23, 24, 25, 64] {
            var parser = TFTMatchLogParser()
            var position = 0
            while position < bytes.count {
                parser.consume(bytes[position..<min(position + size, bytes.count)])
                position += size
            }
            XCTAssertEqual(parser.isInMatch, true, "\(size)")
            XCTAssertEqual(parser.matchesJoined, 2, "\(size)")
        }
    }

    func testProcessStart() throws {
        let started = try XCTUnwrap(ProcessStart.date(of: getpid()))
        XCTAssertLessThanOrEqual(started, Date())
        XCTAssertGreaterThan(started, Date().addingTimeInterval(-24 * 3600))
        XCTAssertNil(ProcessStart.date(of: -1))
    }

    // MARK: - Watcher

    @MainActor
    private final class Events {
        var all: [String] = []
        var uptime: TimeInterval = 1000
    }

    /// The test's own process stands in for TFT.
    @MainActor
    private func makeWatcher(_ events: Events) -> TFTMatchWatcher {
        let watcher = TFTMatchWatcher(logURL: logURL, uptime: { MainActor.assumeIsolated { events.uptime } })
        watcher.matchBegan = { XCTAssertEqual($0, [getpid()]); events.all.append("began") }
        watcher.matchEnded = { XCTAssertEqual($0, [getpid()]); events.all.append("ended") }
        watcher.logIsUnreadable = { events.all.append("unreadable") }
        return watcher
    }

    /// `check` does nothing while the watcher's own check is under way.
    @MainActor
    private func check(_ watcher: TFTMatchWatcher) async {
        for _ in 0..<5 {
            await watcher.check()
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    @MainActor
    func testWatcherReportsEachMatch() async throws {
        let events = Events()
        let watcher = makeWatcher(events)
        XCTAssertTrue(watcher.confirmNoMatch(), "TFT isn't open")
        try append(Self.opened)
        watcher.setProcesses([getpid()])
        XCTAssertFalse(watcher.confirmNoMatch(), "not known yet")
        try append(Self.lobby)
        await check(watcher)
        XCTAssertTrue(watcher.confirmNoMatch())
        XCTAssertEqual(events.all, [], "the lobby is not a match")

        try append(Self.joined)
        XCTAssertFalse(watcher.confirmNoMatch(), "reads the log right away")
        await check(watcher)
        XCTAssertEqual(events.all, ["began"])
        try append(Self.left + Self.joined)
        await check(watcher)
        XCTAssertEqual(events.all, ["began", "ended", "began"])

        watcher.setProcesses([])
        XCTAssertEqual(events.all, ["began", "ended", "began", "ended"], "TFT quit during the match")
        XCTAssertTrue(watcher.confirmNoMatch())
    }

    @MainActor
    func testWatcherSaysOnceThatTheLogIsUnreadable() async {
        let events = Events()
        let watcher = makeWatcher(events)
        watcher.setProcesses([getpid()])
        await check(watcher)
        XCTAssertEqual(events.all, [])
        events.uptime += TFTMatchWatcher.patience
        await check(watcher)
        XCTAssertEqual(events.all, ["unreadable"])
        XCTAssertFalse(watcher.confirmNoMatch())
        watcher.setProcesses([])
    }
}
