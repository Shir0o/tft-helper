import XCTest
@testable import TFTHelperCore

final class SidecarStoreTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tft-helper-sidecar-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
    }

    func testSidecarRoundTripStampsAndSummary() throws {
        let store = try SidecarStore(directoryURL: tempDirectory)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let summary = RiotMatchSummary(
            finalBoard: [
                RiotFinalUnit(characterId: "TFT19_Leona", tier: 2, items: ["Deathblade", "Infinity Edge"])
            ],
            items: ["Deathblade", "Infinity Edge"],
            traits: [RiotTraitSummary(name: "K/DA", numUnits: 3, tierCurrent: 1, tierTotal: 3)],
            lastRound: 28,
            timeEliminated: 1824.5
        )
        var sidecar = Sidecar(
            matchId: "match-1",
            startedAt: start,
            endedAt: start.addingTimeInterval(1900),
            durationSeconds: 1900,
            placement: 2,
            stamps: [],
            riotMatchSummary: summary,
            starred: false
        )
        try store.write(sidecar)
        _ = try store.appendStamp(matchID: "match-1", timestampSeconds: 95.5, label: "Level 6 roll down")
        _ = try store.setStarred(true, matchID: "match-1")

        guard let loaded = try store.load(matchID: "match-1") else {
            return XCTFail("Expected sidecar")
        }
        XCTAssertEqual(loaded.matchId, "match-1")
        XCTAssertEqual(loaded.placement, 2)
        XCTAssertEqual(loaded.durationSeconds, 1900, accuracy: 0.001)
        XCTAssertEqual(loaded.stamps.count, 1)
        XCTAssertEqual(loaded.stamps.first?.timestampSeconds, 95.5)
        XCTAssertEqual(loaded.stamps.first?.label, "Level 6 roll down")
        XCTAssertTrue(loaded.starred)
        XCTAssertEqual(loaded.riotMatchSummary?.finalBoard.count, 1)
        XCTAssertEqual(loaded.riotMatchSummary?.items, ["Deathblade", "Infinity Edge"])
        XCTAssertEqual(loaded.riotMatchSummary?.traits.first?.name, "K/DA")
        XCTAssertEqual(loaded.riotMatchSummary?.lastRound, 28)
        XCTAssertEqual(loaded.riotMatchSummary?.timeEliminated, 1824.5)

        let jsonText = try String(contentsOf: store.sidecarURL(forMatchID: "match-1"), encoding: .utf8)
        XCTAssertTrue(jsonText.contains("\"placement\""))
        XCTAssertTrue(jsonText.contains("\"riotMatchSummary\""))
        XCTAssertFalse(jsonText.lowercased().contains("augment"))
        XCTAssertFalse(jsonText.lowercased().contains("winRate"))

        sidecar.placement = 1
        try store.write(sidecar)
        let list = try store.list()
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.matchId, "match-1")
    }

    func testDeleteRemovesPairedFiles() throws {
        let store = try SidecarStore(directoryURL: tempDirectory)
        let sidecar = Sidecar(matchId: "match-delete", startedAt: Date())
        try store.write(sidecar)
        let pair = store.pathPair(forMatchID: "match-delete")
        try Data("video".utf8).write(to: pair.videoURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: pair.videoURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: pair.sidecarURL.path))
        try store.delete(matchID: "match-delete")
        XCTAssertFalse(FileManager.default.fileExists(atPath: pair.videoURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pair.sidecarURL.path))
    }

    func testRetentionKeepsTwentyGamesAndPreservesStarred() throws {
        let store = try SidecarStore(directoryURL: tempDirectory)
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        for index in 0..<23 {
            let id = String(format: "rec-%02d", index)
            let sidecar = Sidecar(
                matchId: id,
                startedAt: base.addingTimeInterval(Double(index) * 3600),
                durationSeconds: 1800,
                placement: (index % 8) + 1,
                starred: index == 1
            )
            try store.write(sidecar)
            let videoURL = store.videoURL(forMatchID: id)
            try Data("fake-mp4-\(index)".utf8).write(to: videoURL)
        }

        let manager = try RetentionManager(directoryURL: tempDirectory, maxGames: 20)
        let deleted = try manager.enforceLimit()

        // 23 -> 20 requires deleting 3 oldest unstarred: rec-00, skip starred rec-01, rec-02, rec-03.
        XCTAssertEqual(deleted.count, 6) // 3 pairs x (json + mp4)
        let remainingIDs = Set(try store.list().map(\.matchId))
        XCTAssertEqual(remainingIDs.count, 20)
        XCTAssertTrue(remainingIDs.contains("rec-01"), "Starred recording must survive")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.videoURL(forMatchID: "rec-01").path))
        XCTAssertFalse(remainingIDs.contains("rec-00"))
        XCTAssertFalse(remainingIDs.contains("rec-02"))
        XCTAssertFalse(remainingIDs.contains("rec-03"))
        XCTAssertTrue(remainingIDs.contains("rec-22"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.videoURL(forMatchID: "rec-00").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.sidecarURL(forMatchID: "rec-00").path))

        let secondPass = try manager.enforceLimit()
        XCTAssertTrue(secondPass.isEmpty)
    }

    func testRetentionPreservesAllStarredEvenOverCap() throws {
        let store = try SidecarStore(directoryURL: tempDirectory)
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        for index in 0..<22 {
            let id = String(format: "star-%02d", index)
            try store.write(
                Sidecar(
                    matchId: id,
                    startedAt: base.addingTimeInterval(Double(index) * 60),
                    starred: true
                )
            )
            try Data("fake-mp4".utf8).write(to: store.videoURL(forMatchID: id))
        }

        let manager = try RetentionManager(directoryURL: tempDirectory, maxGames: 20)
        let deleted = try manager.enforceLimit()
        XCTAssertTrue(deleted.isEmpty)
        let list = try store.list()
        XCTAssertEqual(list.count, 22)
        XCTAssertTrue(list.allSatisfy(\.starred))
    }
}
