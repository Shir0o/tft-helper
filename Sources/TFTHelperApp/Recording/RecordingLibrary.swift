import AVFoundation
import Foundation
import TFTHelperCore

/// All file access for recordings, in order, on one background queue. Calls
/// made from the main thread run in the order they were made.
final class RecordingLibrary: @unchecked Sendable {
    struct Snapshot: Sendable {
        var recordings: [Sidecar] = []
        /// Match IDs whose MP4 exists.
        var withVideo: Set<String> = []
        var diskUsageBytes: Int64 = 0
    }

    let directoryURL = SidecarStore.defaultDirectoryURL()
    private let queue = DispatchQueue(label: "com.tfthelper.library", qos: .utility)

    /// Runs `work` on the queue and reports back on the main thread.
    func run<T: Sendable>(
        _ work: @escaping @Sendable (SidecarStore) throws -> T,
        completion: @escaping @MainActor @Sendable (Result<T, Error>) -> Void
    ) {
        queue.async { [directoryURL] in
            // Opened each time so that a deleted folder is made again.
            let result = Result { try work(SidecarStore(directoryURL: directoryURL)) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { completion(result) }
            }
        }
    }

    @MainActor
    func run<T: Sendable>(_ work: @escaping @Sendable (SidecarStore) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            run(work) { continuation.resume(with: $0) }
        }
    }

    static func snapshot(of store: SidecarStore) throws -> Snapshot {
        var snapshot = Snapshot(recordings: try store.list())
        for sidecar in snapshot.recordings {
            let pair = store.pathPair(forMatchID: sidecar.matchId)
            if let bytes = fileSize(pair.videoURL) {
                snapshot.withVideo.insert(sidecar.matchId)
                snapshot.diskUsageBytes += bytes
            }
            snapshot.diskUsageBytes += fileSize(pair.sidecarURL) ?? 0
        }
        return snapshot
    }

    /// Repairs recordings that a crash or forced quit left open: fills in the
    /// length from the video, and removes entries that have no video data.
    @MainActor
    func recoverUnfinished() async {
        let unfinished = try? await run { store -> [(matchID: String, videoURL: URL)] in
            var found: [(matchID: String, videoURL: URL)] = []
            for sidecar in try store.list() where sidecar.endedAt == nil {
                let videoURL = store.videoURL(forMatchID: sidecar.matchId)
                if (Self.fileSize(videoURL) ?? 0) > 0 {
                    found.append((sidecar.matchId, videoURL))
                } else if !sidecar.starred {
                    try? store.delete(matchID: sidecar.matchId)
                }
            }
            return found
        }
        for item in unfinished ?? [] {
            guard let seconds = await Self.videoDuration(item.videoURL) else { continue }
            _ = try? await run { store in
                try store.update(matchID: item.matchID) { sidecar in
                    sidecar.durationSeconds = seconds
                    sidecar.endedAt = sidecar.startedAt.addingTimeInterval(seconds)
                }
            }
        }
    }

    /// Length of a playable video, or nil if the file can't be read.
    static func videoDuration(_ url: URL) async -> Double? {
        guard let duration = try? await AVURLAsset(url: url).load(.duration) else { return nil }
        let seconds = duration.seconds
        return seconds.isFinite && seconds > 0 ? seconds : nil
    }

    private static func fileSize(_ url: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }
}
