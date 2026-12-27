import Foundation

/// Adds results to recorded games, one request at a time and only while no
/// game is running and nothing is being recorded.
///
/// A game that starts meanwhile cancels whatever is under way. The games that
/// still need a result are kept, and looked up after that game.
@MainActor
public final class MatchResultsQueue {
    public enum Status: Hashable, Sendable {
        /// Will be looked up later without being asked. Holds what went wrong
        /// the last time, if it was tried.
        case waiting(RiotLookupError?)
        case loading
        case failed(RiotLookupError)
    }

    /// What the app supplies.
    public struct Host {
        /// Asked right before every request. False while a game runs or a
        /// recording is being made.
        public var mayRequest: @MainActor () -> Bool
        public var credentials: @MainActor () async throws -> RiotCredentials
        public var recordings: @MainActor () -> [Sidecar]
        public var save: @MainActor (OwnMatch, _ matchIDs: [String]) async throws -> Void
        public var statusesChanged: @MainActor ([String: Status]) -> Void
        public var now: () -> Date
        public var sleep: (TimeInterval) async throws -> Void

        public init(
            mayRequest: @escaping @MainActor () -> Bool,
            credentials: @escaping @MainActor () async throws -> RiotCredentials,
            recordings: @escaping @MainActor () -> [Sidecar],
            save: @escaping @MainActor (OwnMatch, _ matchIDs: [String]) async throws -> Void,
            statusesChanged: @escaping @MainActor ([String: Status]) -> Void,
            now: @escaping () -> Date = { Date() },
            sleep: @escaping (TimeInterval) async throws -> Void = {
                try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000))
            }
        ) {
            self.mayRequest = mayRequest
            self.credentials = credentials
            self.recordings = recordings
            self.save = save
            self.statusesChanged = statusesChanged
            self.now = now
            self.sleep = sleep
        }
    }

    /// Seconds before each automatic try. Riot publishes a match only after its
    /// last player is out, which can be long after the user has left.
    public static let retryDelays: [TimeInterval] = [60, 180, 360, 720, 1500]
    /// The most requests one game can cause by itself.
    public static let automaticRequestLimit = 16
    /// The most requests one press of the button can cause.
    public static let manualRequestLimit = 10

    private struct Entry {
        let key: String
        var dueAt: Date
        var isAutomatic: Bool
        /// The user asked for the next try.
        var isRequested = false
        var automaticTries = 0
        let budget: RequestBudget
    }

    private let host: Host
    private let lookup: RiotMatchLookup
    private var entries: [Entry] = []
    private var isBlocked = false
    private var worker: Task<Void, Never>?
    /// The worker is past its wait and may have a request under way.
    private var isTrying = false
    private var statuses: [String: Status] = [:] {
        didSet {
            if statuses != oldValue { host.statusesChanged(statuses) }
        }
    }

    public init(transport: any HTTPTransport, host: Host) {
        self.host = host
        lookup = RiotMatchLookup(
            client: RiotClient(transport: transport, mayRequest: host.mayRequest, now: host.now)
        )
    }

    // MARK: - Asking

    /// A recording was saved. Its result is looked up once the match is over.
    public func recordingSaved(gameKey: String) {
        if let index = index(of: gameKey) {
            entries[index].isAutomatic = true
        } else {
            entries.append(Entry(
                key: gameKey,
                dueAt: host.now().addingTimeInterval(Self.retryDelays[0]),
                isAutomatic: true,
                budget: RequestBudget(Self.automaticRequestLimit)
            ))
        }
        if statuses[gameKey] != .loading { statuses[gameKey] = .waiting(nil) }
        startWorker()
    }

    /// Looks the game up now. Does nothing while a game runs.
    public func fetchNow(gameKey: String) {
        guard !isBlocked, host.mayRequest(), !isBlocked, statuses[gameKey] != .loading else { return }
        if let index = index(of: gameKey) {
            entries[index].isRequested = true
            entries[index].dueAt = host.now()
        } else {
            entries.append(Entry(
                key: gameKey,
                dueAt: host.now(),
                isAutomatic: false,
                isRequested: true,
                budget: RequestBudget(Self.manualRequestLimit)
            ))
        }
        statuses[gameKey] = .loading
        startWorker()
    }

    /// Call with true the moment a game or a recording starts, and with false
    /// once both are over.
    public func setBlocked(_ blocked: Bool) {
        guard blocked != isBlocked else { return }
        isBlocked = blocked
        if blocked {
            stopWorker()
            for entry in entries where statuses[entry.key] == .loading {
                statuses[entry.key] = .waiting(nil)
            }
        } else {
            // Not right away: the client may just be reconnecting.
            let earliest = host.now().addingTimeInterval(Self.retryDelays[0])
            for index in entries.indices {
                entries[index].dueAt = max(entries[index].dueAt, earliest)
            }
            startWorker()
        }
    }

    /// Drops everything, for when the account changed or lookups are turned off.
    public func reset() {
        stopWorker()
        entries = []
        statuses = [:]
        lookup.forget()
    }

    // MARK: - Working

    /// Something is being looked up or is about to be. Lets tests wait for it.
    var isBusy: Bool {
        !isBlocked && entries.contains { $0.dueAt <= host.now() }
    }

    private func index(of key: String) -> Int? {
        entries.firstIndex { $0.key == key }
    }

    private func stopWorker() {
        worker?.cancel()
        isTrying = false
    }

    /// Also interrupts a wait, so that an earlier entry gets its turn.
    private func startWorker() {
        guard !isBlocked, !isTrying, !entries.isEmpty else { return }
        let previous = worker
        previous?.cancel()
        worker = Task { [weak self] in
            // Never two at once, even while a cancelled one winds down.
            await previous?.value
            await self?.work()
        }
    }

    private func work() async {
        while !Task.isCancelled, let next = entries.min(by: { $0.dueAt < $1.dueAt }) {
            let wait = next.dueAt.timeIntervalSince(host.now())
            if wait > 0 {
                do { try await host.sleep(wait) } catch { return }
                continue
            }
            isTrying = true
            await tryOnce(next)
            // When cancelled, `isTrying` already belongs to the next worker.
            if Task.isCancelled { return }
            isTrying = false
        }
    }

    private func tryOnce(_ entry: Entry) async {
        let files = host.recordings().filter { $0.gameKey == entry.key }
        guard !files.isEmpty else { // Deleted meanwhile.
            finish(entry.key, .none)
            return
        }
        statuses[entry.key] = .loading
        do {
            let intervals = files.compactMap(\.recordedInterval)
            guard !intervals.isEmpty else { throw RiotLookupError.noMatch }
            guard host.mayRequest() else { throw RiotClient.Refusal.notNow }
            let credentials = try await host.credentials()
            let match = try await lookup.match(for: intervals, credentials: credentials, budget: entry.budget)
            try Task.checkCancellation()
            do {
                try await host.save(match, files.map(\.matchId))
            } catch {
                throw RiotLookupError.saveFailed
            }
            finish(entry.key, .none)
        } catch {
            // Whoever cancelled has already set the state.
            guard !Task.isCancelled else { return }
            handle(error, for: entry.key)
        }
    }

    private func finish(_ key: String, _ status: Status?) {
        entries.removeAll { $0.key == key }
        statuses[key] = status
    }

    private func handle(_ error: Error, for key: String) {
        guard let index = index(of: key) else { return }
        if case RiotClient.Refusal.notNow = error {
            // Normally `setBlocked` comes first. Keep waiting without counting it.
            entries[index].dueAt = host.now().addingTimeInterval(Self.retryDelays[0])
            statuses[key] = .waiting(nil)
            return
        }
        let reason = error as? RiotLookupError ?? .noMatch
        switch reason {
        case .notConfigured, .missingKey, .keyUnreadable, .invalidKey, .accountNotFound:
            // The others would fail in the same way, so don't ask again.
            for entry in entries { finish(entry.key, .failed(reason)) }
            return
        case .rateLimited, .noMatch, .offline, .serverError, .unexpectedResponse, .saveFailed:
            break
        }

        var entry = entries[index]
        if !entry.isRequested { entry.automaticTries += 1 }
        entry.isRequested = false
        guard entry.isAutomatic, reason.isTemporary, entry.budget.remaining > 0,
              entry.automaticTries < Self.retryDelays.count else {
            finish(key, .failed(reason))
            return
        }
        entry.dueAt = host.now().addingTimeInterval(Self.retryDelays[entry.automaticTries])
        if case .rateLimited(let until) = reason { entry.dueAt = max(entry.dueAt, until) }
        entries[index] = entry
        statuses[key] = .waiting(reason)
    }
}
