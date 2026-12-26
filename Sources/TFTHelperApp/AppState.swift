import Combine
import Foundation
import SwiftUI
import TFTHelperCore

@MainActor
final class AppState: ObservableObject {
    let setData: SetData
    private(set) var compStore: CompStore?
    private(set) var sidecarStore: SidecarStore?
    private(set) var retentionManager: RetentionManager?
    let recorder: ScreenRecorder

    @Published var comps: [Comp] = []
    @Published var pinnedCompID: String? {
        didSet {
            if let pinnedCompID {
                UserDefaults.standard.set(pinnedCompID, forKey: "pinnedCompID")
            } else {
                UserDefaults.standard.removeObject(forKey: "pinnedCompID")
            }
        }
    }
    @Published var recordings: [Sidecar] = []
    @Published var isRecording = false
    @Published var recordingStartedAt: Date?
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var lcuConnected = false
    @Published var lcuPhase: GameflowPhase = .none
    @Published var statusMessage: String = ""

    private var timer: Timer?
    private var pollTask: Task<Void, Never>?
    private var globalHotkey: GlobalHotkey?

    private static let apiKeyDefaultsKey = "riotAPIKey"
    private static let retentionDefaultsKey = "retentionLimit"

    init() {
        let loadedSet: SetData
        if let bundled = try? SetData.loadBundled() {
            loadedSet = bundled
        } else {
            loadedSet = SetData(
                setNumber: 19,
                name: "Prismatic Tour",
                patch: DataDragon.defaultVersion,
                champions: [],
                traits: [],
                components: [],
                items: []
            )
        }
        self.setData = loadedSet

        let store = try? SidecarStore()
        let limit = Self.storedRetentionLimit()
        let retention = try? RetentionManager(
            directoryURL: store?.directoryURL ?? SidecarStore.defaultDirectoryURL(),
            maxGames: limit
        )
        self.sidecarStore = store
        self.retentionManager = retention
        self.compStore = try? CompStore()
        self.recorder = ScreenRecorder(
            directoryURL: store?.directoryURL ?? SidecarStore.defaultDirectoryURL(),
            sidecarStore: store,
            retentionManager: retention
        )
        self.pinnedCompID = UserDefaults.standard.string(forKey: "pinnedCompID")

        reloadComps()
        reloadRecordings()
        _ = try? retention?.enforceLimit()

        recorder.onRecordingStateChanged = { [weak self] recording, startedAt in
            Task { @MainActor [weak self] in
                self?.handleRecorderStateChange(isRecording: recording, startedAt: startedAt)
            }
        }

        globalHotkey = GlobalHotkey()
        globalHotkey?.handler = { [weak self] in
            Task { @MainActor [weak self] in
                self?.dropStamp()
            }
        }

        startLCUPolling()
    }

    // MARK: - Menu bar status

    var menuBarTitle: String {
        guard isRecording, recordingStartedAt != nil else {
            return "○ Idle"
        }
        let total = max(0, Int(elapsedSeconds))
        return String(format: "● REC %02d:%02d", total / 60, total % 60)
    }

    var hasRiotAPIKey: Bool {
        let key = UserDefaults.standard.string(forKey: Self.apiKeyDefaultsKey) ?? ""
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var retentionLimit: Int {
        Self.storedRetentionLimit()
    }

    private static func storedRetentionLimit() -> Int {
        let value = UserDefaults.standard.integer(forKey: retentionDefaultsKey)
        return value > 0 ? min(max(value, 1), 200) : 20
    }

    // MARK: - Recording

    func dropStamp() {
        recorder.dropStamp()
        reloadRecordings()
    }

    func toggleRecording() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.recorder.isRecording {
                await self.recorder.stopRecording()
                self.reloadRecordings()
            } else {
                await self.recorder.startRecording()
            }
            self.handleRecorderStateChange(
                isRecording: self.recorder.isRecording,
                startedAt: self.recorder.startedAt
            )
        }
    }

    private func handleRecorderStateChange(isRecording: Bool, startedAt: Date?) {
        self.isRecording = isRecording
        self.recordingStartedAt = startedAt
        if isRecording {
            startTimer()
        } else {
            stopTimer()
            elapsedSeconds = 0
            reloadRecordings()
        }
    }

    private func startTimer() {
        timer?.invalidate()
        guard let startedAt = recordingStartedAt else {
            elapsedSeconds = 0
            return
        }
        elapsedSeconds = Date().timeIntervalSince(startedAt)
        let newTimer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let startedAt = self.recordingStartedAt else { return }
                self.elapsedSeconds = Date().timeIntervalSince(startedAt)
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Recordings library

    func reloadRecordings() {
        recordings = (try? sidecarStore?.list()) ?? []
    }

    func toggleStar(_ sidecar: Sidecar) {
        guard let store = sidecarStore else { return }
        do {
            _ = try store.setStarred(!sidecar.starred, matchID: sidecar.matchId)
            reloadRecordings()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func deleteRecording(_ sidecar: Sidecar) {
        guard let store = sidecarStore else { return }
        do {
            try store.delete(matchID: sidecar.matchId)
            reloadRecordings()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func updateRetentionLimit(_ limit: Int) {
        let clamped = min(max(limit, 1), 200)
        UserDefaults.standard.set(clamped, forKey: Self.retentionDefaultsKey)
        let directory = sidecarStore?.directoryURL ?? SidecarStore.defaultDirectoryURL()
        do {
            let manager = try RetentionManager(directoryURL: directory, maxGames: clamped)
            retentionManager = manager
            recorder.retentionManager = manager
            _ = try manager.enforceLimit()
            reloadRecordings()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    // MARK: - Comps

    func reloadComps() {
        comps = compStore?.comps ?? []
        if let pinnedCompID, !comps.contains(where: { $0.id == pinnedCompID }) {
            self.pinnedCompID = nil
        }
    }

    var pinnedComp: Comp? {
        guard let pinnedCompID else { return nil }
        return comps.first { $0.id == pinnedCompID }
    }

    @discardableResult
    func importTeamCode(_ code: String, name: String? = nil) -> Comp? {
        guard let compStore else { return nil }
        do {
            let comp = try compStore.importTeamCode(code, setData: setData, name: name)
            reloadComps()
            pinnedCompID = comp.id
            statusMessage = "Imported team code."
            return comp
        } catch {
            statusMessage = error.localizedDescription
            return nil
        }
    }

    func pinComp(id: String?) {
        pinnedCompID = id
    }

    func pinBoard(_ board: FlexBoard) {
        guard let compStore else { return }
        let active = board.activeTraitNames.prefix(3).joined(separator: " · ")
        let name = active.isEmpty ? "Flex Board" : "Flex · \(active)"
        let units = board.champions.enumerated().map { index, champion in
            CompUnit(
                championId: champion.id,
                championName: champion.name,
                position: index,
                items: []
            )
        }
        let comp = Comp(
            name: name,
            setNumber: setData.setNumber,
            units: units,
            itemPriority: [],
            parsedChampionIds: board.champions.map(\.id),
            notes: board.activeTraits.filter(\.isActive).map(\.display).joined(separator: " · ")
        )
        do {
            try compStore.add(comp)
            reloadComps()
            pinnedCompID = comp.id
            statusMessage = "Pinned \(name) to Comp & Items."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func deleteComp(_ comp: Comp) {
        guard let compStore else { return }
        do {
            try compStore.remove(id: comp.id)
            reloadComps()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    // MARK: - LCU polling / auto recording

    private func startLCUPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.pollLCUOnce()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    private func pollLCUOnce() async {
        let transport = URLSessionTransport(timeout: 2.5)
        guard let lockfile = Lockfile.current() else {
            if let stats = await LCUClient.fetchLiveClientStats(transport: transport), stats.isTFT {
                lcuConnected = true
                lcuPhase = .inProgress
                if !isRecording, !recorder.isRecording {
                    await recorder.startRecording()
                    handleRecorderStateChange(isRecording: recorder.isRecording, startedAt: recorder.startedAt)
                }
            } else {
                lcuConnected = false
                lcuPhase = .none
            }
            return
        }

        let client = LCUClient(lockfile: lockfile, transport: transport)
        do {
            let phase = try await client.gameflowPhase()
            lcuConnected = true
            lcuPhase = phase

            if phase == .inProgress {
                var fetchedSession: LCUSession?
                do {
                    fetchedSession = try await client.session()
                } catch {
                    fetchedSession = nil
                }
                if let session = fetchedSession, session.isTFT,
                   !isRecording, !recorder.isRecording {
                    await recorder.startRecording()
                    handleRecorderStateChange(isRecording: recorder.isRecording, startedAt: recorder.startedAt)
                }
            } else if phase == .preEndOfGame || phase == .endOfGame || phase == .none || phase == .lobby {
                if isRecording || recorder.isRecording {
                    await recorder.stopRecording()
                    handleRecorderStateChange(isRecording: recorder.isRecording, startedAt: recorder.startedAt)
                    reloadRecordings()
                    await attachPlacementIfAvailable(client: client)
                }
            }
        } catch {
            lcuConnected = false
        }
    }

    private func attachPlacementIfAvailable(client: LCUClient) async {
        guard let store = sidecarStore, let latest = recordings.first else { return }
        var fetchedStats: TFTEoGStats?
        do {
            fetchedStats = try await client.tftEndOfGameStats()
        } catch {
            return
        }
        guard let stats = fetchedStats, let placement = stats.normalizedPlacement else {
            return
        }
        if (try? store.update(matchID: latest.matchId, { sidecar in
            sidecar.placement = placement
        })) != nil {
            reloadRecordings()
        }
    }
}
