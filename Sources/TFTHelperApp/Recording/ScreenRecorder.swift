import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import TFTHelperCore

/// A window to record, looked up through ScreenCaptureKit.
struct CaptureTarget: @unchecked Sendable {
    let info: CaptureWindow
    /// Belongs to a recognised game process, not found by name.
    let isGame: Bool
    /// Immutable snapshot from ScreenCaptureKit, only read.
    let window: SCWindow

    /// Finds the window to record. The game process always wins;
    /// `allowFallback` adds the name-based search for manual starts.
    static func find(gameProcessIDs: Set<Int32>, allowFallback: Bool) async throws -> CaptureTarget? {
        let windows = try await allWindows()
        let ownProcessID = ProcessInfo.processInfo.processIdentifier
        let infos = windows.compactMap { window -> CaptureWindow? in
            guard let app = window.owningApplication, app.processID != ownProcessID else { return nil }
            return CaptureWindow(
                id: window.windowID,
                processID: app.processID,
                title: window.title ?? "",
                appName: app.applicationName,
                bundleID: app.bundleIdentifier,
                width: Double(window.frame.width),
                height: Double(window.frame.height)
            )
        }
        let game = CaptureWindow.gameWindow(in: infos, gameProcessIDs: gameProcessIDs)
        guard let info = game ?? (allowFallback ? CaptureWindow.fallbackWindow(in: infos) : nil),
              let window = windows.first(where: { $0.windowID == info.id }) else {
            return nil
        }
        return CaptureTarget(info: info, isGame: game != nil, window: window)
    }

    /// Whether the window is still there. True when that can't be checked, so
    /// a failed check never ends a recording.
    static func windowExists(id: UInt32) async -> Bool {
        guard let windows = try? await allWindows() else { return true }
        return windows.contains { $0.windowID == id }
    }

    private static func allWindows() async throws -> [SCWindow] {
        // Off-screen windows count too: the game may be in another Space.
        try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false).windows
    }
}

/// One recording of one window into one MP4. Make a new instance each time, so
/// late callbacks from an earlier stream can't reach a newer recording.
///
/// All mutable state belongs to `queue`, which is also where ScreenCaptureKit
/// delivers frames. Nothing runs on the main thread per frame.
final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    enum Failure: Error {
        /// The user ended the capture from the macOS menu bar.
        case stoppedByUser
        /// macOS ended the stream, for example because the window went away.
        case streamEnded(Error)
        case writerFailed(Error)
        case noFrames
    }

    struct Status: Sendable {
        let failure: Failure?
        /// Host time of second 0 of the video. Nil until a frame is written.
        let firstFrameTime: CMTime?
        let secondsSinceLastFrame: Double
    }

    static var now: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    private static let framesPerSecond = 30
    private static let firstFrameTimeout: Double = 10

    private let target: CaptureTarget
    private let videoURL: URL
    private let queue = DispatchQueue(label: "com.tfthelper.capture", qos: .userInitiated)

    // Confined to `queue`.
    private var stream: SCStream?
    private var writer: MovieWriter?
    private var failure: Failure?
    private var lastFrameTime = CMTime.zero

    init(target: CaptureTarget, videoURL: URL) {
        self.target = target
        self.videoURL = videoURL
        super.init()
    }

    /// Starts capturing and returns once the first frame is in the file, with
    /// that frame's host time. On any error, or if the task is cancelled, the
    /// stream is stopped and the file removed.
    func start() async throws -> CMTime {
        do {
            let stream = try await onQueue { try self.prepare() }
            try await stream.startCapture()
            let deadline = CMTimeAdd(Self.now, CMTime(seconds: Self.firstFrameTimeout, preferredTimescale: 600))
            while true {
                try Task.checkCancellation()
                let status = try await self.status()
                if let failure = status.failure { throw failure }
                if let firstFrameTime = status.firstFrameTime { return firstFrameTime }
                guard CMTimeCompare(Self.now, deadline) < 0 else { throw Failure.noFrames }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
        } catch {
            await discard()
            throw error
        }
    }

    func status() async throws -> Status {
        try await onQueue {
            Status(
                failure: self.failure ?? self.writer?.failure.map(Failure.writerFailed),
                firstFrameTime: (self.writer?.frameCount ?? 0) > 0 ? self.writer?.firstFrameTime : nil,
                secondsSinceLastFrame: max(0, CMTimeSubtract(Self.now, self.lastFrameTime).seconds)
            )
        }
    }

    /// Finalizes the MP4 so that it ends at `endTime`. Doesn't wait for the
    /// stream to stop: that may take long, or never finish, once its window is
    /// gone, and the file must not depend on it.
    func finish(at endTime: CMTime) async -> MovieWriter.Outcome? {
        await withCheckedContinuation { (continuation: CheckedContinuation<MovieWriter.Outcome?, Never>) in
            queue.async {
                self.stopStream()
                guard let writer = self.writer else {
                    continuation.resume(returning: nil)
                    return
                }
                self.writer = nil
                writer.finish(at: endTime) { continuation.resume(returning: $0) }
            }
        }
    }

    private func discard() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                self.stopStream()
                self.writer?.discard()
                self.writer = nil
                continuation.resume()
            }
        }
    }

    // MARK: - On `queue`

    private func prepare() throws -> SCStream {
        let filter = SCContentFilter(desktopIndependentWindow: target.window)
        let scale = Double(filter.pointPixelScale)
        let size = CaptureSize.fitting(
            pixelWidth: Double(filter.contentRect.width) * scale,
            pixelHeight: Double(filter.contentRect.height) * scale
        )

        let configuration = SCStreamConfiguration()
        configuration.width = size.width
        configuration.height = size.height
        // If the window is resized later, it is letterboxed, not stretched.
        configuration.scalesToFit = true
        configuration.preservesAspectRatio = true
        configuration.ignoreShadowsSingleWindow = true
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(Self.framesPerSecond))
        // The encoder's own format: less than half the memory of BGRA
        // and no conversion before encoding.
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
        configuration.capturesAudio = false
        configuration.queueDepth = 5
        configuration.showsCursor = false

        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        writer = try MovieWriter(url: videoURL, size: size, framesPerSecond: Self.framesPerSecond)
        lastFrameTime = Self.now
        self.stream = stream
        return stream
    }

    private func stopStream() {
        guard let stream else { return }
        self.stream = nil
        // Fails if the stream has already ended, which is fine.
        stream.stopCapture { _ in
            withExtendedLifetime(stream) {}
        }
    }

    private func onQueue<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            queue.async {
                continuation.resume(with: Result { try work() })
            }
        }
    }

    // MARK: - SCStreamOutput / SCStreamDelegate

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid, let writer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(
                sampleBuffer,
                createIfNecessary: false
              ) as? [[SCStreamFrameInfo: Any]],
              let statusValue = attachments.first?[.status] as? Int,
              SCFrameStatus(rawValue: statusValue) == .complete,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }
        lastFrameTime = Self.now
        writer.append(pixelBuffer, at: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async {
            // Nil once we stopped it ourselves.
            guard self.stream != nil, self.failure == nil else { return }
            self.stream = nil
            let stoppedByUser = (error as? SCStreamError)?.code == .userStopped
            self.failure = stoppedByUser ? .stoppedByUser : .streamEnded(error)
        }
    }
}
