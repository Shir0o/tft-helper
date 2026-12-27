import AppKit
import AVFoundation
import Combine
import CoreGraphics
import CoreMedia
import Foundation
import ScreenCaptureKit
import TFTHelperCore

/// Owns recording: starts and stops with the game, keeps the stamps and the
/// library, and handles screen recording permission.
///
/// It knows about the game what macOS reports, which apps are running and which
/// windows they have, and from `TFTMatchWatcher` whether a TFT match is on.
/// Results from Riot are added to finished recordings by `MatchResults`.
@MainActor
final class RecordingController: ObservableObject {
    enum Phase: Equatable {
        case idle, waitingForWindow, recording, stopping
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var startedAt: Date?
    @Published private(set) var elapsedSeconds: TimeInterval = 0
    @Published private(set) var stampCount = 0
    /// A match is on. TFT or League being open in the lobby doesn't count.
    @Published private(set) var gameRunning = false
    @Published private(set) var recordings: [Sidecar] = []
    @Published private(set) var diskUsageBytes: Int64 = 0
    @Published var errorMessage: String?
    @Published private(set) var needsScreenPermission = false
    @Published var autoRecord: Bool {
        didSet {
            guard autoRecord != oldValue else { return }
            UserDefaults.standard.set(autoRecord, forKey: Self.autoRecordKey)
            if autoRecord {
                startAutomaticallyIfNeeded()
            } else if phase == .waitingForWindow, startIsAutomatic {
                startTask?.cancel()
            }
        }
    }

    /// Called once a recording and its data are safely on disk.
    var recordingSaved: ((Sidecar) -> Void)?

    var isRecording: Bool { phase == .recording }

    var menuBarTitle: String {
        guard isRecording else { return "○" }
        let total = max(0, Int(elapsedSeconds))
        return String(format: "● %02d:%02d", total / 60, total % 60)
    }

    private struct ActiveRecording {
        let recorder: ScreenRecorder
        let target: CaptureTarget
        /// Host time of second 0 of the video.
        let firstFrameTime: CMTime
        var sidecar: Sidecar

        var seconds: Double {
            max(0, CMTimeSubtract(ScreenRecorder.now, firstFrameTime).seconds)
        }
    }

    private enum StopReason {
        case manual, gameEnded, switchingToGame, quitting
        case failed(ScreenRecorder.Failure)
    }

    private static let autoRecordKey = "autoRecord"
    private static let retentionKey = "retentionLimit"
    static let permissionMessage = "需要「螢幕錄製」權限才能錄影。請在「系統設定」>「隱私權與安全性」中允許 TFT Helper，然後重新開啟 App。"
    private static let diskFullMessage = "磁碟空間不足，錄影已停止。請清出空間後再錄影。"
    private static let windowTimeout: TimeInterval = 90
    private static let windowRetrySeconds = 2.0
    /// Between tries after `windowTimeout`, for as long as the game runs.
    private static let slowRetrySeconds = 15.0
    private static let maxRestartsPerGame = 5
    /// Seconds without a new frame before checking what happened to the window.
    private static let stallSeconds = 10.0

    private let library = RecordingLibrary()
    private var withVideo: Set<String> = []
    private var active: ActiveRecording?
    private var startTask: Task<Void, Never>?
    private var startIsAutomatic = false
    private var stopTask: Task<Void, Never>?
    private var hotkey: GlobalHotkey?
    private var timer: Timer?
    private var activityToken: NSObjectProtocol?
    private var observers: [NSObjectProtocol] = []
    private var runningAppsObservation: NSKeyValueObservation?

    private let tft = TFTMatchWatcher()
    /// The processes of the match that is on.
    private var gameProcessIDs: Set<pid_t> = []
    /// No automatic start until the next game: the user stopped by hand, or
    /// recording keeps failing.
    private var isPausedForGame = false
    private var restartsThisGame = 0
    /// Ties together the files of the game that is running.
    private var gameID: String?
    private var didRequestPermission = false
    /// Host time of a wake from sleep after which no frame has arrived yet.
    private var wokeAt: CMTime?
    private var isCheckingStatus = false
    private var nextWindowCheck = Date.distantPast
    private var isQuitting = false

    init() {
        autoRecord = UserDefaults.standard.object(forKey: Self.autoRecordKey) as? Bool ?? true
        // Only checks; the system prompt waits until the user wants to record.
        needsScreenPermission = !CGPreflightScreenCaptureAccess()

        observeSystem()
        Task { [weak self] in
            await self?.library.recoverUnfinished()
            self?.reload()
        }
        reload()
        // The app may have been opened in the middle of a game.
        refreshRunningGames()
    }

    // MARK: - Game process

    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            workspace.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      Self.isGame(app) else { return }
                let processID = app.processIdentifier
                MainActor.assumeIsolated { self?.gameStarted([processID]) }
            },
            workspace.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                    return
                }
                let processID = app.processIdentifier
                MainActor.assumeIsolated { self?.gameEnded(processID) }
            },
            workspace.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.wokeAt = ScreenRecorder.now }
            },
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.appBecameActive() }
            }
        ]
        // Also covers apps for which macOS posts no launch notification.
        runningAppsObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refreshRunningGames() }
        }

        tft.matchBegan = { [weak self] in self?.gameStarted($0) }
        tft.matchEnded = { [weak self] processIDs in
            for processID in processIDs { self?.gameEnded(processID) }
        }
        tft.logIsUnreadable = { [weak self] in
            guard let self, self.autoRecord, self.phase == .idle else { return }
            self.errorMessage = "無法得知 TFT 的對戰何時開始，所以不會自動錄影。請在對戰開始後按「開始錄影」。"
        }
    }

    nonisolated private static func isGame(_ app: NSRunningApplication) -> Bool {
        GameProcess.isGameClient(
            bundleID: app.bundleIdentifier,
            bundlePath: app.bundleURL?.path ?? app.executableURL?.path,
            name: app.localizedName
        )
    }

    nonisolated private static func isTFT(_ app: NSRunningApplication) -> Bool {
        GameProcess.isTFTClient(
            bundleID: app.bundleIdentifier,
            bundlePath: app.bundleURL?.path ?? app.executableURL?.path
        )
    }

    private func refreshRunningGames() {
        let apps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        for app in apps where Self.isGame(app) {
            gameStarted([app.processIdentifier])
        }
        tft.setProcesses(Set(apps.filter(Self.isTFT).map(\.processIdentifier)))
    }

    /// Whether no match is on and nothing is being recorded, checked right now
    /// rather than from the last notification. False if TFT is open and its
    /// log doesn't say.
    func confirmNoGame() -> Bool {
        refreshRunningGames()
        return tft.confirmNoMatch() && !gameRunning && phase == .idle
    }

    private func gameStarted(_ processIDs: Set<pid_t>) {
        guard !processIDs.isSubset(of: gameProcessIDs) else { return }
        gameProcessIDs.formUnion(processIDs)
        gameRunning = true
        gameID = UUID().uuidString
        isPausedForGame = false
        restartsThisGame = 0
        switchToGameIfNeeded()
        startAutomaticallyIfNeeded()
    }

    /// The process quit, or the TFT match in it is over.
    private func gameEnded(_ processID: pid_t) {
        let wasGame = gameProcessIDs.remove(processID) != nil
        gameRunning = !gameProcessIDs.isEmpty
        // Also covers a window found by name whose app was not recognised.
        if active?.target.info.processID == processID {
            stop(.gameEnded)
        }
        if wasGame, !gameRunning {
            gameID = nil
            isPausedForGame = false
            if phase == .waitingForWindow {
                startTask?.cancel()
            }
        }
    }

    // MARK: - Start

    func toggleRecording() {
        switch phase {
        case .idle:
            // This may start a recording by itself.
            _ = confirmNoGame()
            if phase == .idle {
                isPausedForGame = false
                start(automatic: false)
            }
        case .waitingForWindow:
            isPausedForGame = gameRunning
            startTask?.cancel()
        case .recording:
            stop(.manual)
        case .stopping:
            break
        }
    }

    private func startAutomaticallyIfNeeded() {
        guard autoRecord, gameRunning, !isPausedForGame, phase == .idle else { return }
        start(automatic: true)
    }

    /// A recording of some other window (such as the lobby, started by hand)
    /// gives way once the game itself opens. Also with automatic recording
    /// off: the user asked for a recording and wants the game, not the lobby.
    private func switchToGameIfNeeded() {
        guard gameRunning, phase == .recording, let active, !active.target.isGame else { return }
        stop(.switchingToGame)
    }

    private func start(automatic: Bool) {
        guard phase == .idle, startTask == nil, !isQuitting else { return }
        guard checkPermission(mayPrompt: !automatic) else { return }
        errorMessage = nil
        phase = .waitingForWindow
        startIsAutomatic = automatic
        startTask = Task { [weak self] in
            await self?.runStart(automatic: automatic)
        }
    }

    private func runStart(automatic: Bool) async {
        // The game's window opens a while after its process. Without a game
        // process there is nothing to wait for.
        let waitsForGame = gameRunning
        // Uptime stops while the Mac sleeps, so sleep doesn't use up the wait.
        let deadline = ProcessInfo.processInfo.systemUptime + (waitsForGame ? Self.windowTimeout : 0)
        var lastSeen: CaptureWindow?
        var failure: Error?
        var started: ActiveRecording?
        var hasWarned = false

        while !Task.isCancelled {
            let isLate = ProcessInfo.processInfo.systemUptime >= deadline
            var isUnconfirmed = false
            do {
                let target = try await CaptureTarget.find(
                    gameProcessIDs: gameProcessIDs,
                    // Once the game itself is known, no other window will do.
                    allowFallback: !automatic && gameProcessIDs.isEmpty
                )
                // A window that is still opening can change size, and the
                // video's size is fixed at the start. So an automatic start
                // needs to see it unchanged twice.
                if let target, !automatic || target.info.isUnchanged(from: lastSeen) {
                    started = try await begin(target)
                    break
                }
                lastSeen = target?.info
                isUnconfirmed = target != nil
                failure = nil
            } catch {
                failure = error
                if Self.isPermissionError(error) || Self.isDiskFull(error) { break }
            }
            // An automatic start keeps trying until the game quits or the user
            // cancels: the window may be minimised or on its way back.
            if isLate, !automatic { break }
            if isLate, !hasWarned {
                hasWarned = true
                errorMessage = "還沒收到遊戲畫面，會繼續嘗試。請確認遊戲視窗沒有縮到最小。"
            }
            let pause = isLate && !isUnconfirmed ? Self.slowRetrySeconds : Self.windowRetrySeconds
            try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
        }

        startTask = nil
        if let started {
            // A cancelled start (game quit, second click) still ends up as a
            // proper file here if it was cancelled at the very last moment.
            didStart(started)
            if Task.isCancelled { stop(gameRunning ? .manual : .gameEnded) }
            return
        }
        phase = .idle
        if Task.isCancelled {
            errorMessage = nil
            // A new game may have opened while this was being cancelled.
            startAutomaticallyIfNeeded()
        } else if let failure, Self.isPermissionError(failure) {
            reportMissingPermission()
        } else if let failure {
            errorMessage = Self.message(forStartError: failure)
        } else {
            errorMessage = waitsForGame
                ? "找不到遊戲視窗，沒有開始錄影。請確認遊戲畫面已開啟，再按一次錄影。"
                : "找不到遊戲視窗。請先開啟遊戲，再開始錄影。"
            // The game may have opened during the search.
            if !waitsForGame { startAutomaticallyIfNeeded() }
        }
    }

    private func begin(_ target: CaptureTarget) async throws -> ActiveRecording {
        let matchID = Self.makeMatchID()
        let gameID = gameID
        // Also makes the folder.
        let videoURL = try await library.run { $0.videoURL(forMatchID: matchID) }
        let recorder = ScreenRecorder(target: target, videoURL: videoURL)
        let firstFrameTime = try await recorder.start()
        // Wall-clock time of the first frame, not of the click.
        let age = max(0, CMTimeSubtract(ScreenRecorder.now, firstFrameTime).seconds)
        let sidecar = Sidecar(matchId: matchID, gameId: gameID, startedAt: Date().addingTimeInterval(-age))
        return ActiveRecording(
            recorder: recorder,
            target: target,
            firstFrameTime: firstFrameTime,
            sidecar: sidecar
        )
    }

    private func didStart(_ recording: ActiveRecording) {
        active = recording
        errorMessage = nil
        startedAt = recording.sidecar.startedAt
        elapsedSeconds = recording.seconds
        stampCount = 0
        needsScreenPermission = false
        wokeAt = nil
        phase = .recording
        saveActiveSidecar()

        // Keeps macOS from throttling the app while the game is in front. The
        // Mac may still sleep when idle.
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Recording the game window"
        )
        // Registered only while recording, so ⌘⇧M works normally in other apps
        // the rest of the time.
        hotkey = GlobalHotkey()
        hotkey?.handler = { [weak self] in
            MainActor.assumeIsolated { self?.dropStamp() }
        }
        if hotkey == nil {
            errorMessage = "快捷鍵 ⌘⇧M 目前無法使用，仍可用按鈕加上標記。"
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        switchToGameIfNeeded()
    }

    // MARK: - While recording

    func dropStamp() {
        guard phase == .recording, var active else { return }
        active.sidecar.stamps.append(Stamp(timestampSeconds: active.seconds))
        self.active = active
        stampCount = active.sidecar.stamps.count
        saveActiveSidecar()
    }

    /// Written at the start and on every stamp, so a crash loses nothing.
    private func saveActiveSidecar() {
        guard let sidecar = active?.sidecar else { return }
        library.run { try $0.write(sidecar) } completion: { [weak self] result in
            if case .failure = result {
                self?.errorMessage = "無法儲存錄影資料與標記。請檢查磁碟空間與「影片」檔案夾的權限。"
            }
        }
    }

    private func tick() {
        guard phase == .recording, let active else { return }
        elapsedSeconds = active.seconds

        // In case the terminate notification was missed. Signal 0 only asks
        // the system whether the process exists.
        let processID = active.target.info.processID
        if kill(processID, 0) == -1, errno == ESRCH {
            gameEnded(processID)
            return
        }

        guard !isCheckingStatus else { return }
        isCheckingStatus = true
        Task { [weak self] in
            let failure = await self?.findFailure(in: active)
            guard let self else { return }
            self.isCheckingStatus = false
            // The recording may have ended or been replaced meanwhile.
            if let failure, self.active?.recorder === active.recorder {
                self.stop(.failed(failure))
            }
        }
    }

    private func findFailure(in recording: ActiveRecording) async -> ScreenRecorder.Failure? {
        guard let status = try? await recording.recorder.status() else { return nil }
        if let failure = status.failure { return failure }
        // A window that doesn't change sends no frames, so silence alone is
        // not a failure. It is one if the window is gone, or if the stream
        // didn't come back after sleep.
        if let wokeAt {
            let secondsAwake = CMTimeSubtract(ScreenRecorder.now, wokeAt).seconds
            if status.secondsSinceLastFrame < secondsAwake {
                self.wokeAt = nil
            } else if secondsAwake >= Self.stallSeconds {
                return .noFrames
            }
        }
        guard status.secondsSinceLastFrame >= Self.stallSeconds else { return nil }
        guard Date() >= nextWindowCheck else { return nil }
        nextWindowCheck = Date().addingTimeInterval(Self.stallSeconds)
        return await CaptureTarget.windowExists(id: recording.target.info.id) ? nil : .noFrames
    }

    // MARK: - Stop

    private func stop(_ reason: StopReason) {
        guard phase == .recording, let active else { return }
        phase = .stopping
        let endTime = ScreenRecorder.now
        timer?.invalidate()
        timer = nil
        hotkey = nil
        if case .manual = reason { isPausedForGame = gameRunning }
        if case .failed(.stoppedByUser) = reason { isPausedForGame = gameRunning }
        stopTask = Task { [weak self] in
            await self?.finish(active, at: endTime, reason: reason)
        }
    }

    private func finish(_ recording: ActiveRecording, at endTime: CMTime, reason: StopReason) async {
        let outcome = await recording.recorder.finish(at: endTime)
        var sidecar = recording.sidecar
        sidecar.durationSeconds = outcome?.durationSeconds ?? 0
        let completed = outcome?.completed ?? false
        if !completed {
            // The file ends at its last fragment, so ask the file itself.
            let videoURL = pathPair(for: sidecar).videoURL
            sidecar.durationSeconds = await RecordingLibrary.videoDuration(videoURL) ?? sidecar.durationSeconds
        }
        sidecar.endedAt = sidecar.startedAt.addingTimeInterval(sidecar.durationSeconds)

        let finalSidecar = sidecar
        let limit = retentionLimit
        var isSaved = true
        do {
            let snapshot = try await library.run { store in
                try store.write(finalSidecar)
                // The recording is safe by now; failing to delete an old one
                // isn't worth an error.
                _ = try? RetentionManager(directoryURL: store.directoryURL, maxGames: limit)
                    .enforceLimit(protecting: [finalSidecar.matchId])
                return try RecordingLibrary.snapshot(of: store)
            }
            show(snapshot, excluding: nil)
        } catch {
            isSaved = false
            errorMessage = "錄影已停止，但無法儲存錄影資料。請檢查磁碟空間。"
        }

        if let activityToken {
            ProcessInfo.processInfo.endActivity(activityToken)
        }
        activityToken = nil
        active = nil
        stopTask = nil
        startedAt = nil
        elapsedSeconds = 0
        stampCount = 0
        phase = .idle
        // Still list the video, with the data written while recording.
        if isSaved { recordingSaved?(finalSidecar) } else { reload() }

        afterStop(reason, completed: completed, error: outcome?.error)
    }

    private func afterStop(_ reason: StopReason, completed: Bool, error: Error?) {
        guard case .failed(let failure) = reason else {
            if Self.isDiskFull(error) {
                errorMessage = Self.diskFullMessage
            } else if !completed {
                errorMessage = "錄影檔沒有正常完成，可能只保存了一部分。"
            }
            if case .switchingToGame = reason, gameRunning {
                start(automatic: true)
            } else {
                startAutomaticallyIfNeeded()
            }
            return
        }

        var diskIsFull = Self.isDiskFull(error)
        if case .writerFailed(let writerError) = failure {
            diskIsFull = diskIsFull || Self.isDiskFull(writerError)
        }
        restartsThisGame += 1
        if diskIsFull || restartsThisGame > Self.maxRestartsPerGame {
            isPausedForGame = gameRunning
        }
        if case .stoppedByUser = failure {
            return // On purpose, so there is nothing to report.
        }
        if gameRunning, !isPausedForGame {
            // Go on in a new file, also when this one was started by hand.
            start(automatic: true)
        } else {
            errorMessage = diskIsFull ? Self.diskFullMessage : "錄影意外中斷，已保存中斷前的畫面。"
        }
    }

    /// Finalizes the MP4 before the app quits.
    func stopForQuit() async {
        isQuitting = true
        startTask?.cancel()
        // Nothing worth keeping is lost if a start doesn't wind down in time.
        for _ in 0..<30 where startTask != nil {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        stop(.quitting)
        await stopTask?.value
        // Wait for stars, placements and deletions still being written.
        _ = try? await library.run { _ in }
    }

    // MARK: - Permission

    /// Asks macOS at most once per launch, and only after the user pressed
    /// record: an automatic start must not put a dialog over the game.
    private func checkPermission(mayPrompt: Bool) -> Bool {
        if CGPreflightScreenCaptureAccess() {
            needsScreenPermission = false
            return true
        }
        if mayPrompt, !didRequestPermission {
            didRequestPermission = true
            if CGRequestScreenCaptureAccess() {
                needsScreenPermission = false
                return true
            }
        }
        reportMissingPermission()
        return false
    }

    private func reportMissingPermission() {
        needsScreenPermission = true
        errorMessage = Self.permissionMessage
    }

    func openScreenRecordingSettings() {
        // Asking adds the app to the list in System Settings.
        didRequestPermission = true
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func appBecameActive() {
        if needsScreenPermission, CGPreflightScreenCaptureAccess() {
            needsScreenPermission = false
            errorMessage = nil
            // The game may have been running before permission was given.
            startAutomaticallyIfNeeded()
        }
        refreshRunningGames()
    }

    // MARK: - Library

    var retentionLimit: Int {
        let stored = UserDefaults.standard.integer(forKey: Self.retentionKey)
        return stored > 0 ? min(stored, 200) : 20
    }

    func setRetentionLimit(_ n: Int) {
        let limit = min(max(n, 1), 200)
        guard limit != retentionLimit else { return }
        objectWillChange.send()
        UserDefaults.standard.set(limit, forKey: Self.retentionKey)
        let protected = Set([active?.sidecar.matchId].compactMap { $0 })
        change(failureMessage: "無法刪除部分舊錄影。") { store in
            try RetentionManager(directoryURL: store.directoryURL, maxGames: limit)
                .enforceLimit(protecting: protected)
        }
    }

    func toggleStar(_ s: Sidecar) {
        let starred = !s.starred
        change(failureMessage: "無法更新錄影資料。") { try $0.setStarred(starred, matchID: s.matchId) }
    }

    func setPlacement(_ p: Int?, for s: Sidecar) {
        guard p.map((1...8).contains) ?? true else { return }
        change(failureMessage: "無法更新錄影資料。") { store in
            try store.update(matchID: s.matchId) { $0.placement = p }
        }
    }

    /// Adds Riot's result to all files of one game.
    func addResult(_ match: OwnMatch, to matchIDs: [String]) async throws {
        let snapshot = try await library.run { store in
            for matchID in matchIDs {
                do {
                    try store.update(matchID: matchID) { $0.add(match) }
                } catch SidecarStoreError.notFound {
                    // Deleted meanwhile.
                }
            }
            return try RecordingLibrary.snapshot(of: store)
        }
        show(snapshot, excluding: active?.sidecar.matchId)
    }

    func delete(_ s: Sidecar) {
        guard s.matchId != active?.sidecar.matchId else { return }
        change(failureMessage: "無法刪除錄影。") { try $0.delete(matchID: s.matchId) }
    }

    /// Changes files in the background, then shows the new state.
    private func change<T: Sendable>(
        failureMessage: String,
        _ work: @escaping @Sendable (SidecarStore) throws -> T
    ) {
        library.run(work) { [weak self] result in
            if case .failure = result {
                self?.errorMessage = failureMessage
            }
        }
        reload()
    }

    private func reload() {
        library.run { try RecordingLibrary.snapshot(of: $0) } completion: { [weak self] result in
            guard let self, case .success(let snapshot) = result else { return }
            self.show(snapshot, excluding: self.active?.sidecar.matchId)
        }
    }

    /// The active recording is shown by `phase`, not in the list.
    private func show(_ snapshot: RecordingLibrary.Snapshot, excluding activeMatchID: String?) {
        withVideo = snapshot.withVideo
        recordings = snapshot.recordings.filter { $0.matchId != activeMatchID }
        diskUsageBytes = snapshot.diskUsageBytes
    }

    private func pathPair(for s: Sidecar) -> (videoURL: URL, sidecarURL: URL) {
        SidecarStore.pathPair(forMatchID: s.matchId, in: library.directoryURL)
    }

    func videoURL(for s: Sidecar) -> URL? {
        withVideo.contains(s.matchId) ? pathPair(for: s).videoURL : nil
    }

    func revealInFinder(_ s: Sidecar) {
        NSWorkspace.shared.activateFileViewerSelecting([videoURL(for: s) ?? pathPair(for: s).sidecarURL])
    }

    func copyPaths(_ s: Sidecar) {
        let paths = [videoURL(for: s), pathPair(for: s).sidecarURL].compactMap { $0?.path }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    func openVideo(_ s: Sidecar) {
        guard let url = videoURL(for: s), NSWorkspace.shared.open(url) else {
            errorMessage = "找不到這場錄影的影片檔。"
            return
        }
    }

    // MARK: - Helpers

    private static func makeMatchID() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "set19-\(formatter.string(from: Date()))-\(UUID().uuidString.prefix(6))"
    }

    private static func isPermissionError(_ error: Error) -> Bool {
        (error as? SCStreamError)?.code == .userDeclined
    }

    private static func isDiskFull(_ error: Error?) -> Bool {
        guard let error else { return false }
        if (error as? AVError)?.code == .diskFull { return true }
        let nsError = error as NSError
        if nsError.domain == NSPOSIXErrorDomain, nsError.code == Int(ENOSPC) { return true }
        if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileWriteOutOfSpaceError { return true }
        return isDiskFull(nsError.userInfo[NSUnderlyingErrorKey] as? Error)
    }

    private static func message(forStartError error: Error) -> String {
        if isDiskFull(error) {
            return "磁碟空間不足，無法開始錄影。請清出空間後再試一次。"
        }
        if case ScreenRecorder.Failure.noFrames = error {
            return "收不到遊戲畫面。請確認遊戲視窗沒有縮到最小，再試一次。"
        }
        return "無法開始錄影：\(error.localizedDescription)"
    }
}
