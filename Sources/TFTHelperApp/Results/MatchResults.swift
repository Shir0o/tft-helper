import Foundation
import Observation
import TFTHelperCore

/// Settings and state of the optional results from Riot's official API. Off
/// until the user turns it on, and nothing is requested while it is off.
/// `MatchResultsQueue` decides when to ask.
@MainActor
@Observable
final class MatchResults {
    struct Draft: Equatable {
        var isEnabled = false
        var riotID = ""
        var region = RiotRegion.taiwan
        /// Empty keeps the saved key.
        var newKey = ""
        var removesKey = false
    }

    /// Bundled names and pictures for Riot's IDs.
    static let names: RiotNames? = (try? SetData.loadBundled()).map(RiotNames.init)

    private(set) var isEnabled: Bool
    private(set) var riotID: String
    private(set) var region: RiotRegion
    /// A game runs or a recording is being made, so nothing may be requested.
    private(set) var isBlocked = false
    /// By `Sidecar.gameKey`.
    private(set) var statuses: [String: MatchResultsQueue.Status] = [:]

    private static let enabledKey = "matchResultsEnabled"
    private static let riotIDKey = "riotID"
    private static let regionKey = "riotRegion"

    @ObservationIgnored private var queue: MatchResultsQueue?
    /// Read from the keychain once per launch at most.
    @ObservationIgnored private var key: String?

    init(controller: RecordingController) {
        let defaults = UserDefaults.standard
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        riotID = defaults.string(forKey: Self.riotIDKey) ?? ""
        region = defaults.string(forKey: Self.regionKey).flatMap(RiotRegion.init) ?? .taiwan

        queue = MatchResultsQueue(transport: URLSessionTransport(), host: .init(
            mayRequest: { [weak controller] in controller?.confirmNoGame() ?? false },
            credentials: { [weak self] in
                guard let self else { throw CancellationError() }
                return try await self.credentials()
            },
            recordings: { [weak controller] in controller?.recordings ?? [] },
            save: { [weak controller] match, matchIDs in
                try await controller?.addResult(match, to: matchIDs)
            },
            statusesChanged: { [weak self] in self?.statuses = $0 }
        ))
        controller.recordingSaved = { [weak self] sidecar in
            // Without a game ID the recording wasn't of a running game.
            guard let self, self.isEnabled, sidecar.gameId != nil else { return }
            self.queue?.recordingSaved(gameKey: sidecar.gameKey)
        }
    }

    func setBlocked(_ blocked: Bool) {
        guard blocked != isBlocked else { return }
        isBlocked = blocked
        queue?.setBlocked(blocked)
    }

    func fetch(_ sidecar: Sidecar) {
        guard isEnabled else { return }
        queue?.fetchNow(gameKey: sidecar.gameKey)
    }

    // MARK: - Settings

    var draft: Draft {
        Draft(isEnabled: isEnabled, riotID: riotID, region: region)
    }

    /// Saves the settings, or returns what is wrong with them and changes nothing.
    func apply(_ draft: Draft) -> String? {
        guard draft != self.draft else { return nil }
        let parsedID = RiotID(draft.riotID)
        let isIDEmpty = draft.riotID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard parsedID != nil || (isIDEmpty && !draft.isEnabled) else {
            return "Riot ID 要包含名稱和標籤，例如「玩家#TW2」。"
        }
        var newKey: String?
        if !draft.newKey.isEmpty {
            guard let clean = RiotCredentials.cleanKey(draft.newKey) else {
                return "API 金鑰的格式不對，請重新貼上。"
            }
            newKey = clean
        }
        if draft.isEnabled, newKey == nil, draft.removesKey || !RiotKeychain.hasKey() {
            return "請輸入 API 金鑰，或關閉取得戰績。"
        }

        do {
            if let newKey {
                try RiotKeychain.save(newKey)
            } else if draft.removesKey {
                try RiotKeychain.delete()
            }
        } catch {
            return newKey == nil ? "無法從鑰匙圈移除金鑰。" : "無法把金鑰存到鑰匙圈。"
        }
        // Results and player IDs belong to the old account and key.
        queue?.reset()
        if newKey != nil || draft.removesKey { key = newKey }

        isEnabled = draft.isEnabled
        riotID = parsedID?.description ?? ""
        region = draft.region
        let defaults = UserDefaults.standard
        defaults.set(isEnabled, forKey: Self.enabledKey)
        defaults.set(riotID, forKey: Self.riotIDKey)
        defaults.set(region.rawValue, forKey: Self.regionKey)
        return nil
    }

    private func credentials() async throws -> RiotCredentials {
        guard isEnabled, let id = RiotID(riotID) else { throw RiotLookupError.notConfigured }
        let region = region
        if key == nil {
            // Off the main thread: macOS may ask the user for permission here.
            let read = await Task.detached { Result { try RiotKeychain.read() } }.value
            try Task.checkCancellation()
            guard case .success(let saved) = read else { throw RiotLookupError.keyUnreadable }
            key = saved
        }
        guard let key, let credentials = RiotCredentials(riotID: id, region: region, apiKey: key) else {
            throw RiotLookupError.missingKey
        }
        return credentials
    }
}
