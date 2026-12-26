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

    // MARK: - Files from older versions

    /// As written by the first release, before the match lookup was removed.
    private let oldSidecarJSON = """
    {
      "durationSeconds" : 1900,
      "endedAt" : "2023-11-14T22:44:59Z",
      "matchId" : "set19-20231114-221320-ABC123",
      "placement" : 3,
      "riotMatchSummary" : {
        "finalBoard" : [
          { "characterId" : "TFT19_Leona", "items" : ["Deathblade"], "tier" : 2 }
        ],
        "items" : ["Deathblade"],
        "lastRound" : 28,
        "timeEliminated" : 1824.5,
        "traits" : [
          { "name" : "K/DA", "numUnits" : 3, "tierCurrent" : 1, "tierTotal" : 3 }
        ]
      },
      "stamps" : [
        { "id" : "6F1C5E0A-6B1B-4C55-9E0B-0F0C1D2E3F40", "label" : "Level 6", "timestampSeconds" : 95.5 }
      ],
      "starred" : true,
      "startedAt" : "2023-11-14T22:13:20Z"
    }
    """

    func testOldFileLoadsAndKeepsItsSummaryOnUpdate() throws {
        let store = try SidecarStore(directoryURL: tempDirectory)
        let id = "set19-20231114-221320-ABC123"
        let url = store.sidecarURL(forMatchID: id)
        XCTAssertEqual(url.lastPathComponent, "\(id).json")
        try Data(oldSidecarJSON.utf8).write(to: url)

        let original = try XCTUnwrap(try store.list().first)
        XCTAssertEqual(original.startedAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(original.placement, 3)
        XCTAssertTrue(original.starred)
        XCTAssertEqual(original.stamps.first?.label, "Level 6")
        XCTAssertEqual(original.riotMatchSummary?.finalBoard.first?.characterId, "TFT19_Leona")

        try store.update(matchID: id) { $0.placement = 1 }
        try store.setStarred(false, matchID: id)

        let updated = try XCTUnwrap(try store.load(matchID: id))
        XCTAssertEqual(updated.placement, 1)
        XCTAssertFalse(updated.starred)
        XCTAssertEqual(updated.riotMatchSummary, original.riotMatchSummary)
        XCTAssertEqual(updated.stamps, original.stamps)
        XCTAssertEqual(updated.endedAt, original.endedAt)

        // The keys stay the same, so older versions can read the file too.
        func keys(_ data: Data) throws -> Set<String> {
            Set(try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any]).keys)
        }
        XCTAssertEqual(try keys(Data(contentsOf: url)), try keys(Data(oldSidecarJSON.utf8)))
    }

    func testMinimalOldFileLoads() throws {
        let store = try SidecarStore(directoryURL: tempDirectory)
        let json = #"{ "matchId" : "old", "startedAt" : "2023-11-14T22:13:20Z" }"#
        try Data(json.utf8).write(to: store.sidecarURL(forMatchID: "old"))
        let loaded = try XCTUnwrap(try store.load(matchID: "old"))
        XCTAssertNil(loaded.endedAt)
        XCTAssertNil(loaded.placement)
        XCTAssertNil(loaded.riotMatchSummary)
        XCTAssertEqual(loaded.stamps, [])
        XCTAssertFalse(loaded.starred)
    }

    // MARK: - Retention

    private func writeRecordings(_ count: Int, starred: Set<Int> = []) throws -> SidecarStore {
        let store = try SidecarStore(directoryURL: tempDirectory)
        for index in 0..<count {
            try store.write(Sidecar(
                matchId: "rec-\(index)",
                startedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 3600),
                starred: starred.contains(index)
            ))
            try Data("mp4".utf8).write(to: store.videoURL(forMatchID: "rec-\(index)"))
        }
        return store
    }

    func testRetentionLeavesOtherFilesAlone() throws {
        let store = try writeRecordings(3)
        let others = ["holiday.mp4", "notes.json", "renamed.json", "renamed.mp4", "set19-orphan.mp4"]
        for name in others {
            let url = tempDirectory.appendingPathComponent(name)
            // A copy of a sidecar under another name isn't a recording.
            let text = name == "renamed.json" ? oldSidecarJSON : "{}"
            try Data(text.utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: url.path)
        }

        let deleted = try RetentionManager(directoryURL: tempDirectory, maxGames: 2).enforceLimit()
        XCTAssertEqual(Set(deleted.map(\.lastPathComponent)), ["rec-0.json", "rec-0.mp4"])
        for name in others {
            XCTAssertTrue(FileManager.default.fileExists(atPath: tempDirectory.appendingPathComponent(name).path), name)
        }
        XCTAssertNotNil(try store.load(matchID: "rec-1"))
    }

    func testFilesOfOneGameCountOnceAndGoTogether() throws {
        func file(_ id: String, game: String?, hour: Double, starred: Bool = false) -> Sidecar {
            Sidecar(matchId: id, gameId: game, startedAt: Date(timeIntervalSince1970: hour * 3600), starred: starred)
        }
        let files = [
            file("a", game: nil, hour: 1),
            file("b1", game: "b", hour: 2), file("b2", game: "b", hour: 3),
            file("c1", game: "c", hour: 4), file("c2", game: "c", hour: 5), file("c3", game: "c", hour: 6)
        ]
        func excess(_ files: [Sidecar], _ limit: Int) -> [String] {
            RetentionManager.excess(in: files, limit: limit).map(\.matchId)
        }
        XCTAssertEqual(excess(files, 3), [])
        XCTAssertEqual(excess(files, 2), ["a"])
        XCTAssertEqual(excess(files, 1), ["a", "b1", "b2"])
        let starred = files + [file("b3", game: "b", hour: 3.5, starred: true)]
        XCTAssertEqual(excess(starred, 1), ["a"], "a star keeps the whole game")
    }

    func testRetentionNeverDeletesProtectedOrNewestRecording() throws {
        let store = try writeRecordings(5, starred: [1, 2])
        let manager = try RetentionManager(directoryURL: tempDirectory, maxGames: 1)
        try manager.enforceLimit(protecting: ["rec-0"])
        XCTAssertEqual(Set(try store.list().map(\.matchId)), ["rec-0", "rec-1", "rec-2", "rec-4"])
        try manager.enforceLimit()
        XCTAssertEqual(Set(try store.list().map(\.matchId)), ["rec-1", "rec-2", "rec-4"])
    }
}

#if canImport(AVFoundation)
import AVFoundation
import CoreVideo

/// Writes synthetic frames, because the timeline can only be checked in a
/// real file.
final class MovieWriterTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tft-helper-movie-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Like a Mac that has been on for a day: far from zero.
    private let bootOffset = CMTime(value: 86_400 * 600 + 123, timescale: 600)
    private let size = CaptureSize.fitting(pixelWidth: 640, pixelHeight: 400)

    private func makePixelBuffer() throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(
            kCFAllocatorDefault, size.width, size.height,
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]] as CFDictionary, &buffer
        )
        return try XCTUnwrap(buffer)
    }

    private func appendWhenReady(_ writer: MovieWriter, _ buffer: CVPixelBuffer, at time: CMTime) async throws {
        for _ in 0..<500 {
            if writer.append(buffer, at: time) { return }
            if let failure = writer.failure {
                // Virtual machines may lack an HEVC encoder.
                throw XCTSkip("No video encoder here: \(failure)")
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Frame at \(time.seconds) was never accepted")
    }

    private func finish(_ writer: MovieWriter, at time: CMTime) async -> MovieWriter.Outcome {
        await withCheckedContinuation { continuation in
            writer.finish(at: time) { continuation.resume(returning: $0) }
        }
    }

    func testTimelineStartsAtZeroAndKeepsEveryFrame() async throws {
        let url = directory.appendingPathComponent("timeline.mp4")
        let writer = try MovieWriter(url: url, size: size)
        let buffer = try makePixelBuffer()
        for index in 0..<45 {
            let time = CMTimeAdd(bootOffset, CMTime(value: CMTimeValue(index), timescale: 15))
            try await appendWhenReady(writer, buffer, at: time)
        }
        XCTAssertEqual(writer.firstFrameTime, bootOffset)
        XCTAssertFalse(writer.append(buffer, at: bootOffset), "Times must increase")

        // The picture stays still for the last seconds.
        let outcome = await finish(writer, at: CMTimeAdd(bootOffset, CMTime(value: 4, timescale: 1)))
        XCTAssertTrue(outcome.completed, "\(String(describing: outcome.error))")
        XCTAssertEqual(outcome.frameCount, 45)
        XCTAssertEqual(outcome.durationSeconds, 4, accuracy: 0.01)

        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(duration.seconds, 2.9)
        XCTAssertLessThan(duration.seconds, 4.1)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let (range, naturalSize) = try await track.load(.timeRange, .naturalSize)
        XCTAssertEqual(range.start.seconds, 0, accuracy: 0.001)
        XCTAssertEqual(naturalSize, CGSize(width: size.width, height: size.height))

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var times: [Double] = []
        while let sample = output.copyNextSampleBuffer() {
            if CMSampleBufferGetNumSamples(sample) > 0 {
                times.append(CMSampleBufferGetPresentationTimeStamp(sample).seconds)
            }
        }
        XCTAssertEqual(times.count, 45)
        XCTAssertEqual(times.first ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(times.last ?? -1, 44.0 / 15.0, accuracy: 0.01)
    }

    func testFileWithoutFramesIsRemoved() async throws {
        let url = directory.appendingPathComponent("empty.mp4")
        let writer = try MovieWriter(url: url, size: size)
        let outcome = await finish(writer, at: bootOffset)
        XCTAssertFalse(outcome.completed)
        XCTAssertEqual(outcome.frameCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testUnfinishedFileIsPlayable() async throws {
        let url = directory.appendingPathComponent("open.mp4")
        let copy = directory.appendingPathComponent("copy.mp4")
        let writer = try MovieWriter(url: url, size: size, fragmentSeconds: 2)
        let buffer = try makePixelBuffer()
        for index in 0..<150 {
            let time = CMTimeAdd(bootOffset, CMTime(value: CMTimeValue(index), timescale: 15))
            try await appendWhenReady(writer, buffer, at: time)
        }

        // What is on disk now is what a crash would leave behind.
        var recovered = 0.0
        for _ in 0..<50 where recovered <= 2 {
            try await Task.sleep(nanoseconds: 100_000_000)
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: url, to: copy)
            let duration = try? await AVURLAsset(url: copy).load(.duration)
            recovered = duration.flatMap { $0.isNumeric ? $0.seconds : nil } ?? 0
        }
        writer.discard()
        XCTAssertGreaterThan(recovered, 2)
    }
}
#endif
