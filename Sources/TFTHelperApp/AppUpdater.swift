import AppKit
import Combine
import Sparkle

@MainActor
final class AppUpdater: ObservableObject {
    private var controller: SPUStandardUpdaterController?
    private var cancellable: AnyCancellable?

    /// Whether the release workflow built the Sparkle public key in, which is
    /// what turns the updater on. Local and ad-hoc builds leave it off.
    var isAvailable: Bool {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @Published private(set) var canCheckForUpdates = false

    init() {
        guard isAvailable else { return }
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        cancellable = controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] value in
                self?.canCheckForUpdates = value
            }
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}
