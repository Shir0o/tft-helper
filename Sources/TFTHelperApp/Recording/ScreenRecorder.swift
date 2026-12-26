import AVFoundation
import Combine
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit
import TFTHelperCore

/// Records only the TFT window with ScreenCaptureKit into a hardware HEVC
/// 1080p/30fps MP4 and writes a paired Sidecar JSON.
final class ScreenRecorder: NSObject, ObservableObject, SCStreamOutput, SCStreamDelegate {
    @Published private(set) var isRecording = false
    @Published private(set) var startedAt: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var currentMatchID: String?

    var sidecarStore: SidecarStore?
    var retentionManager: RetentionManager?
    var onRecordingStateChanged: ((Bool, Date?) -> Void)?

    private let directoryURL: URL
    private let captureQueue = DispatchQueue(label: "com.tfthelper.capture")
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var chapterInput: AVAssetWriterInput?
    private var chapterAdaptor: AVAssetWriterInputMetadataAdaptor?
    private var sessionStarted = false
    private var sessionStartPTS: CMTime = .zero
    private var activeSidecar: Sidecar?

    init(
        directoryURL: URL = SidecarStore.defaultDirectoryURL(),
        sidecarStore: SidecarStore? = nil,
        retentionManager: RetentionManager? = nil
    ) {
        self.directoryURL = directoryURL
        self.sidecarStore = sidecarStore ?? (try? SidecarStore(directoryURL: directoryURL))
        self.retentionManager = retentionManager ?? (try? RetentionManager(directoryURL: directoryURL))
        super.init()
    }

    // MARK: - Start / stop

    func startRecording() async {
        guard !isRecording else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let window = tftWindow(in: content.windows) else {
                setError("TFT window not found. Start a windowed TFT game first.")
                return
            }

            let startDate = Date()
            let matchID = makeMatchID(for: startDate)
            let sidecar = Sidecar(matchId: matchID, startedAt: startDate)
            let store = sidecarStore ?? (try? SidecarStore(directoryURL: directoryURL))
            if let store {
                try store.write(sidecar)
            } else {
                throw RecorderError.storageUnavailable
            }

            let videoURL = store?.videoURL(forMatchID: matchID)
                ?? directoryURL.appendingPathComponent("\(matchID).mp4")
            let width = 1920
            let height = 1080
            let fps = 30

            let writer = try AVAssetWriter(outputURL: videoURL, fileType: .mp4)
            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 6_000_000,
                    AVVideoExpectedSourceFrameRateKey: fps,
                    AVVideoMaxKeyFrameIntervalKey: fps
                ]
            ]
            let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            videoInput.expectsMediaDataInRealTime = true
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: videoInput,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height
                ]
            )
            guard writer.canAdd(videoInput) else {
                throw RecorderError.cannotAddVideoInput
            }
            writer.add(videoInput)

            var chapterInput: AVAssetWriterInput?
            var chapterAdaptor: AVAssetWriterInputMetadataAdaptor?
            if let (input, metadataAdaptor) = makeChapterInput(), writer.canAdd(input) {
                writer.add(input)
                chapterInput = input
                chapterAdaptor = metadataAdaptor
            }

            guard writer.startWriting() else {
                throw writer.error ?? RecorderError.writerStartFailed
            }

            let configuration = SCStreamConfiguration()
            configuration.width = width
            configuration.height = height
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
            configuration.pixelFormat = kCVPixelFormatType_32BGRA
            configuration.capturesAudio = false
            configuration.queueDepth = 5
            configuration.showsCursor = false

            let filter = SCContentFilter(desktopIndependentWindow: window)
            let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)

            self.writer = writer
            self.videoInput = videoInput
            self.pixelBufferAdaptor = adaptor
            self.chapterInput = chapterInput
            self.chapterAdaptor = chapterAdaptor
            self.sessionStarted = false
            self.sessionStartPTS = .zero
            self.stream = stream
            self.activeSidecar = sidecar
            self.currentMatchID = matchID
            self.startedAt = startDate
            self.isRecording = true
            self.lastError = nil

            try await stream.startCapture()
            onRecordingStateChanged?(true, startDate)
        } catch {
            cleanupFailedStart()
            setError(error.localizedDescription)
        }
    }

    func stopRecording() async {
        guard isRecording else { return }
        let endDate = Date()
        let stoppedStream = stream
        stream = nil

        if let stoppedStream {
            do {
                try await stoppedStream.stopCapture()
            } catch {
                // Capture may already have stopped (e.g. game client closed); still finalize the file.
            }
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            captureQueue.async { [weak self] in
                guard let self else {
                    continuation.resume()
                    return
                }
                self.videoInput?.markAsFinished()
                self.chapterInput?.markAsFinished()
                if let writer = self.writer, writer.status == .writing {
                    writer.finishWriting {
                        continuation.resume()
                    }
                } else {
                    if let writer = self.writer, writer.status == .unknown {
                        writer.cancelWriting()
                    }
                    continuation.resume()
                }
            }
        }

        if let matchID = currentMatchID,
           let store = sidecarStore,
           var sidecar = try? store.load(matchID: matchID) {
            sidecar.endedAt = endDate
            sidecar.durationSeconds = max(0, endDate.timeIntervalSince(sidecar.startedAt))
            activeSidecar = sidecar
            try? store.write(sidecar)
        }

        writer = nil
        videoInput = nil
        pixelBufferAdaptor = nil
        chapterInput = nil
        chapterAdaptor = nil
        sessionStarted = false

        _ = try? retentionManager?.enforceLimit()

        isRecording = false
        startedAt = nil
        currentMatchID = nil
        onRecordingStateChanged?(false, nil)
    }

    // MARK: - Stamps / chapters

    func dropStamp(label: String? = nil) {
        guard isRecording,
              let startDate = startedAt,
              let matchID = currentMatchID else {
            return
        }
        let timestamp = max(0, Date().timeIntervalSince(startDate))
        let trimmedLabel = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        let storedLabel: String?
        let chapterLabel: String
        if let trimmedLabel, !trimmedLabel.isEmpty {
            storedLabel = trimmedLabel
            chapterLabel = trimmedLabel
        } else {
            storedLabel = nil
            chapterLabel = "Stamp"
        }

        if let store = sidecarStore {
            do {
                var sidecar = try store.load(matchID: matchID)
                    ?? activeSidecar
                    ?? Sidecar(matchId: matchID, startedAt: startDate)
                sidecar.stamps.append(Stamp(timestampSeconds: timestamp, label: storedLabel))
                try store.write(sidecar)
                activeSidecar = sidecar
            } catch {
                lastError = error.localizedDescription
            }
        }

        captureQueue.async { [weak self] in
            guard let self,
                  let chapterInput = self.chapterInput,
                  let chapterAdaptor = self.chapterAdaptor,
                  chapterInput.isReadyForMoreMediaData,
                  let writer = self.writer,
                  writer.status == .writing else {
                return
            }
            let item = AVMutableMetadataItem()
            item.identifier = AVMetadataIdentifier(rawValue: "mdta/com.apple.quicktime.chapter")
            item.value = chapterLabel as NSString
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            item.extendedLanguageTag = "und"
            let start = CMTime(seconds: timestamp, preferredTimescale: 600)
            let duration = CMTime(seconds: 1, preferredTimescale: 600)
            let group = AVTimedMetadataGroup(
                items: [item],
                timeRange: CMTimeRange(start: start, duration: duration)
            )
            _ = chapterAdaptor.append(group)
        }
    }

    // MARK: - SCStreamOutput / SCStreamDelegate

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let statusValue = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: statusValue),
              status == .complete else {
            return
        }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        guard let writer,
              let videoInput,
              let pixelBufferAdaptor,
              writer.status == .writing else {
            return
        }

        if !sessionStarted {
            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            writer.startSession(atSourceTime: pts)
            sessionStartPTS = pts
            sessionStarted = true
        }

        guard videoInput.isReadyForMoreMediaData else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let relativePTS = CMTimeSubtract(pts, sessionStartPTS)
        _ = pixelBufferAdaptor.append(pixelBuffer, withPresentationTime: relativePTS)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lastError = error.localizedDescription
            if self.isRecording {
                Task { [weak self] in
                    await self?.stopRecording()
                }
            }
        }
    }

    // MARK: - Helpers

    private enum RecorderError: Error, LocalizedError {
        case storageUnavailable
        case cannotAddVideoInput
        case writerStartFailed

        var errorDescription: String? {
            switch self {
            case .storageUnavailable:
                return "Unable to open ~/Movies/TFTHelper storage."
            case .cannotAddVideoInput:
                return "Unable to add the HEVC video input."
            case .writerStartFailed:
                return "Unable to start the MP4 asset writer."
            }
        }
    }

    private func makeMatchID(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suffix = String(UUID().uuidString.prefix(6))
        return "set19-\(formatter.string(from: date))-\(suffix)"
    }

    private func tftWindow(in windows: [SCWindow]) -> SCWindow? {
        let candidates = windows.filter { window in
            let owner = window.owningApplication?.applicationName ?? ""
            let title = window.title ?? ""
            let bundle = window.owningApplication?.bundleIdentifier ?? ""
            let looksLikeTFT = owner.localizedCaseInsensitiveContains("League of Legends")
                || owner.localizedCaseInsensitiveContains("Teamfight Tactics")
                || title.localizedCaseInsensitiveContains("Teamfight Tactics")
                || title.localizedCaseInsensitiveContains("League of Legends")
                || bundle.localizedCaseInsensitiveContains("com.riotgames")
            return looksLikeTFT && window.frame.width > 200 && window.frame.height > 150
        }
        return candidates.first(where: { ($0.title ?? "").localizedCaseInsensitiveContains("Teamfight Tactics") })
            ?? candidates.first
    }

    private func makeChapterInput() -> (AVAssetWriterInput, AVAssetWriterInputMetadataAdaptor)? {
        let specification: [String: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/com.apple.quicktime.chapter",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_UTF8 as String
        ]
        var formatDescription: CMFormatDescription?
        let status = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [specification] as CFArray,
            formatDescriptionOut: &formatDescription
        )
        guard status == noErr, let formatDescription else { return nil }
        let input = AVAssetWriterInput(
            mediaType: .metadata,
            outputSettings: nil,
            sourceFormatHint: formatDescription
        )
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: input)
        return (input, adaptor)
    }

    private func cleanupFailedStart() {
        stream = nil
        if let writer, writer.status == .writing || writer.status == .unknown {
            writer.cancelWriting()
        }
        writer = nil
        videoInput = nil
        pixelBufferAdaptor = nil
        chapterInput = nil
        chapterAdaptor = nil
        sessionStarted = false
        isRecording = false
        startedAt = nil
        currentMatchID = nil
        activeSidecar = nil
    }

    private func setError(_ message: String) {
        lastError = message
    }
}
