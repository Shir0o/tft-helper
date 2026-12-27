import Foundation

/// Reports when a match starts and ends in the standalone TFT client. Reads
/// the log only while the client is open.
@MainActor
public final class TFTMatchWatcher {
    /// Both get the client's processes.
    public var matchBegan: ((Set<Int32>) -> Void)?
    public var matchEnded: ((Set<Int32>) -> Void)?
    /// The client has been open for a while and its log still says nothing, so
    /// matches will go unnoticed. At most once per run of the client.
    public var logIsUnreadable: (() -> Void)?

    public private(set) var state = TFTMatchState.unknown

    private static let interval: TimeInterval = 3
    /// TFT opens its first map within seconds of its launch.
    static let patience: TimeInterval = 120

    private let logURL: URL
    private let uptime: () -> TimeInterval
    private var log: LogFile
    private var processIDs: Set<Int32> = []
    private var matchProcessIDs: Set<Int32> = []
    private var openedAt: TimeInterval = 0
    private var hasReportedLog = false
    private var isChecking = false
    private var timer: Timer?
    private var activity: NSObjectProtocol?

    public init(
        logURL: URL = TFTMatchLogReader.defaultURL,
        uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.logURL = logURL
        self.uptime = uptime
        log = LogFile(url: logURL)
    }

    /// Call with every running process of the client whenever that changes.
    public func setProcesses(_ ids: Set<Int32>) {
        guard ids != processIDs else { return }
        let isAnotherRun = processIDs.isDisjoint(with: ids)
        processIDs = ids
        guard isAnotherRun else { return }
        clientClosed()
        if !ids.isEmpty { clientOpened() }
    }

    /// Whether no match is on, read from the log right now. False if that
    /// isn't known.
    public func confirmNoMatch() -> Bool {
        guard !processIDs.isEmpty else { return true }
        // The first read can be long, so it is left to `check`.
        guard state != .unknown else { return false }
        let latest = log.pollNow(clientStartedAt: clientStartedAt)
        apply(latest)
        return latest == .lobby
    }

    private var clientStartedAt: Date? {
        processIDs.compactMap(ProcessStart.date(of:)).max()
    }

    private func clientOpened() {
        openedAt = uptime()
        // Without this, macOS slows the timer down while the game covers the
        // app's window. The Mac may still sleep when idle.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Waiting for a match to start"
        )
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkInBackground() }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        checkInBackground()
    }

    private func clientClosed() {
        timer?.invalidate()
        timer = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        log = LogFile(url: logURL)
        isChecking = false
        hasReportedLog = false
        state = .unknown
        endMatch()
    }

    private func checkInBackground() {
        Task { [weak self] in await self?.check() }
    }

    func check() async {
        guard !isChecking, !processIDs.isEmpty else { return }
        isChecking = true
        let log = log
        let latest = await log.poll(clientStartedAt: clientStartedAt)
        // The client may have quit meanwhile.
        guard log === self.log else { return }
        isChecking = false
        apply(latest)
        if state == .unknown, !hasReportedLog, uptime() - openedAt >= Self.patience {
            hasReportedLog = true
            logIsUnreadable?()
        }
    }

    private func apply(_ latest: TFTMatchState) {
        // A log that can't be read for a moment doesn't end a match.
        guard latest != .unknown, latest != state else { return }
        state = latest
        endMatch()
        if case .match = latest {
            matchProcessIDs = processIDs
            matchBegan?(matchProcessIDs)
        }
    }

    private func endMatch() {
        guard !matchProcessIDs.isEmpty else { return }
        let ids = matchProcessIDs
        matchProcessIDs = []
        matchEnded?(ids)
    }
}

/// Keeps file access off the main thread and in order.
private final class LogFile: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.tfthelper.tft-log", qos: .utility)
    /// Confined to `queue`.
    private var reader: TFTMatchLogReader

    init(url: URL) {
        reader = TFTMatchLogReader(url: url)
    }

    func poll(clientStartedAt: Date?) async -> TFTMatchState {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.reader.poll(clientStartedAt: clientStartedAt)) }
        }
    }

    func pollNow(clientStartedAt: Date?) -> TFTMatchState {
        queue.sync { reader.poll(clientStartedAt: clientStartedAt) }
    }
}
