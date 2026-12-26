#if canImport(AVFoundation)
import AVFoundation
import CoreMedia
import CoreVideo
import Foundation

/// Writes captured frames to an HEVC MP4. It lives in Core so CI can check the
/// timeline with synthetic frames.
///
/// Timeline: the first written frame is second 0, and every later frame is
/// placed by its distance from that one. Not thread safe: use one serial queue.
///
/// There is no chapter track. AVFoundation doesn't accept timed metadata in an
/// MP4, so stamps live in the sidecar only, measured on this same timeline.
public final class MovieWriter: @unchecked Sendable {
    public struct Outcome: Sendable {
        /// The file was finalized normally.
        public let completed: Bool
        public let frameCount: Int
        public let durationSeconds: Double
        public let error: Error?
    }

    public let url: URL
    /// Host time of the first written frame. Nil until there is one.
    public private(set) var firstFrameTime: CMTime?
    public private(set) var frameCount = 0

    /// Set once the file can't take any more frames (disk full, encoder lost…).
    public var failure: Error? {
        writer.status == .failed ? (writer.error ?? AVError(.unknown)) : nil
    }

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var lastTime = CMTime.zero
    private var finished = false

    /// The file is written in fragments, so after a crash or power loss it
    /// should still play up to the last one.
    public init(
        url: URL,
        size: CaptureSize,
        framesPerSecond: Int = 30,
        codec: AVVideoCodecType = .hevc,
        fragmentSeconds: Double = 10
    ) throws {
        self.url = url
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.initialMovieFragmentInterval = CMTime(seconds: 1, preferredTimescale: 600)
        writer.movieFragmentInterval = CMTime(seconds: fragmentSeconds, preferredTimescale: 600)

        // 6 Mbit/s at 1080p, less for smaller windows.
        let pixels = Double(size.width * size.height)
        let bitRate = max(1_500_000, Int(6_000_000 * pixels / Double(1920 * 1080)))
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: size.width,
            AVVideoHeightKey: size.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitRate,
                AVVideoExpectedSourceFrameRateKey: framesPerSecond,
                AVVideoMaxKeyFrameIntervalKey: framesPerSecond * 2,
                AVVideoAllowFrameReorderingKey: false
            ] as [String: Any]
        ])
        input.expectsMediaDataInRealTime = true
        // No pool attributes: ScreenCaptureKit supplies the pixel buffers.
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)

        guard writer.canAdd(input) else { throw AVError(.unknown) }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? AVError(.unknown) }
    }

    /// Appends a frame stamped with the host clock. Returns false if it was
    /// dropped, which is normal when the encoder is briefly busy.
    @discardableResult
    public func append(_ pixelBuffer: CVPixelBuffer, at hostTime: CMTime) -> Bool {
        guard !finished, hostTime.isNumeric, writer.status == .writing, input.isReadyForMoreMediaData else {
            return false
        }
        let time: CMTime
        if let firstFrameTime {
            time = CMTimeSubtract(hostTime, firstFrameTime)
            // Times must increase; a repeated one would fail the whole file.
            guard CMTimeCompare(time, lastTime) > 0 else { return false }
        } else {
            // The session starts with the frame that defines second 0, so
            // nothing can be appended before it.
            time = .zero
            writer.startSession(atSourceTime: .zero)
            firstFrameTime = hostTime
        }
        guard adaptor.append(pixelBuffer, withPresentationTime: time) else { return false }
        lastTime = time
        frameCount += 1
        return true
    }

    /// Finalizes the file. The last frame is held until `hostTime`, so the
    /// duration covers stamps made while the picture didn't change. A file
    /// without frames is removed.
    public func finish(at hostTime: CMTime, completion: @escaping @Sendable (Outcome) -> Void) {
        guard !finished else {
            completion(outcome(end: lastTime))
            return
        }
        finished = true
        guard frameCount > 0, let firstFrameTime else {
            discardFile()
            completion(Outcome(completed: false, frameCount: 0, durationSeconds: 0, error: writer.error))
            return
        }
        var end = lastTime
        if hostTime.isNumeric {
            end = CMTimeMaximum(end, CMTimeSubtract(hostTime, firstFrameTime))
        }
        guard writer.status == .writing else {
            completion(outcome(end: lastTime))
            return
        }
        writer.endSession(atSourceTime: end)
        input.markAsFinished()
        let finalEnd = end
        writer.finishWriting {
            completion(self.outcome(end: finalEnd))
        }
    }

    /// Stops writing and removes the file.
    public func discard() {
        finished = true
        discardFile()
    }

    private func outcome(end: CMTime) -> Outcome {
        Outcome(
            completed: writer.status == .completed,
            frameCount: frameCount,
            durationSeconds: max(0, end.seconds),
            error: writer.error
        )
    }

    private func discardFile() {
        if writer.status == .writing {
            writer.cancelWriting()
        }
        try? FileManager.default.removeItem(at: url)
    }
}
#endif
