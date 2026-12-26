import Combine
import Foundation
import Observation
import TFTHelperCore

enum MainTab: CaseIterable, Identifiable {
    case recordings, builder

    var id: Self { self }

    var title: String {
        switch self {
        case .recordings: return "錄影"
        case .builder: return "羈絆組陣"
        }
    }

    var symbol: String {
        switch self {
        case .recordings: return "film.stack"
        case .builder: return "hexagon"
        }
    }
}

/// Mirrors `RecordingController` one property at a time.
///
/// The controller is an `ObservableObject`, so observing it directly would
/// redraw a view for every published change, including the clock that ticks
/// each second. Views read this instead and redraw only for what they use.
@MainActor
@Observable
final class AppModel {
    let controller: RecordingController

    var selectedTab: MainTab = .recordings
    var isShowingSettings = false

    private(set) var phase: RecordingController.Phase = .idle
    /// Only the clock and the menu bar title may read this.
    private(set) var elapsedSeconds = 0
    private(set) var stampCount = 0
    private(set) var gameRunning = false
    private(set) var recordings: [Sidecar] = []
    private(set) var diskUsageBytes: Int64 = 0
    private(set) var errorMessage: String?
    private(set) var needsScreenPermission = false
    private(set) var autoRecord = true
    private(set) var retentionLimit = 20

    @ObservationIgnored private var subscriptions: Set<AnyCancellable> = []

    init(controller: RecordingController) {
        self.controller = controller
        retentionLimit = controller.retentionLimit
        // Launch argument used by CI to screenshot a tab: -startTab builder
        if UserDefaults.standard.string(forKey: "startTab") == "builder" { selectedTab = .builder }
        subscribe()
    }

    private func subscribe() {
        controller.$phase.removeDuplicates()
            .sink { [weak self] in self?.phaseChanged(to: $0) }
            .store(in: &subscriptions)
        controller.$elapsedSeconds.map { Int(max(0, $0)) }.removeDuplicates()
            .sink { [weak self] in self?.elapsedSeconds = $0 }
            .store(in: &subscriptions)
        controller.$stampCount.removeDuplicates()
            .sink { [weak self] in self?.stampCount = $0 }
            .store(in: &subscriptions)
        controller.$gameRunning.removeDuplicates()
            .sink { [weak self] in self?.gameRunning = $0 }
            .store(in: &subscriptions)
        controller.$recordings.removeDuplicates()
            .sink { [weak self] in self?.recordings = $0 }
            .store(in: &subscriptions)
        controller.$diskUsageBytes.removeDuplicates()
            .sink { [weak self] in self?.diskUsageBytes = $0 }
            .store(in: &subscriptions)
        controller.$errorMessage.removeDuplicates()
            .sink { [weak self] in self?.errorMessage = $0 }
            .store(in: &subscriptions)
        controller.$needsScreenPermission.removeDuplicates()
            .sink { [weak self] in self?.needsScreenPermission = $0 }
            .store(in: &subscriptions)
        controller.$autoRecord.removeDuplicates()
            .sink { [weak self] in self?.autoRecord = $0 }
            .store(in: &subscriptions)
    }

    // MARK: - Follow the game

    /// Shows the builder when a recording starts and the recordings when it
    /// ends. Nothing else ever changes the tab except the user.
    private func phaseChanged(to new: RecordingController.Phase) {
        let old = phase
        phase = new
        let wasActive = Self.isActive(old)
        if !wasActive && new == .recording {
            selectedTab = .builder
        } else if wasActive && !Self.isActive(new) {
            selectedTab = .recordings
        }
    }

    private static func isActive(_ phase: RecordingController.Phase) -> Bool {
        phase == .recording || phase == .stopping
    }

    // MARK: - Reading

    var isRecording: Bool { phase == .recording }

    var menuBarTitle: String {
        // Reading these makes the menu bar label follow them.
        _ = phase
        _ = elapsedSeconds
        return controller.menuBarTitle
    }

    /// How many recordings `setRetentionLimit(limit)` would delete now.
    func deletions(ifLimitedTo limit: Int) -> Int {
        // The recording in progress is not in the list but counts as one.
        let total = recordings.count + (Self.isActive(phase) ? 1 : 0)
        let unstarred = recordings.filter { !$0.starred }.count
        return min(max(0, total - limit), unstarred)
    }

    // MARK: - Changing

    func dismissError() {
        controller.errorMessage = nil
    }

    func applySettings(autoRecord: Bool, retentionLimit: Int) {
        if autoRecord != controller.autoRecord {
            controller.autoRecord = autoRecord
        }
        if retentionLimit != controller.retentionLimit {
            controller.setRetentionLimit(retentionLimit)
            self.retentionLimit = controller.retentionLimit
        }
    }
}
