import Foundation
import Observation
import TFTHelperCore

/// The saved comps, the one on screen and the edit in progress. It follows the
/// folder, so a comp shows up as soon as Claude saves it. It knows nothing
/// about the match being played.
@MainActor
@Observable
final class CompLibrary {
    /// Nil only if the bundled set data is missing.
    let catalog: CompCatalog?
    let icons: ItemIconLibrary
    /// Finds the names in notes, to show them with icons.
    let nameFinder: CompNameFinder?

    private(set) var comps: [Comp] = []
    var selectedID: UUID?
    var isConnectingClaude = false
    private(set) var problem: String?

    /// A copy being edited. Nothing is saved until `finishEditing`.
    private(set) var draft: Comp?
    /// The unit picked on the board, waiting for the hex to move to.
    private(set) var movingUnitID: UUID?

    @ObservationIgnored private let store: CompStore
    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?

    /// - Parameter mayDownload: False while a game runs or a recording is being made.
    init(store: CompStore = CompStore(), mayDownload: @escaping @MainActor @Sendable () -> Bool) {
        self.store = store
        let catalog = try? CompCatalog.loadBundled()
        self.catalog = catalog
        nameFinder = catalog.map(CompNameFinder.init(catalog:))
        icons = ItemIconLibrary(catalog: catalog, mayRequest: mayDownload)
        comps = store.list()
        // Launch argument used by CI to screenshot a comp: -selectedComp newest
        if UserDefaults.standard.string(forKey: "selectedComp") == "newest" { selectedID = comps.first?.id }
        watch()
    }

    var selected: Comp? { comps.first { $0.id == selectedID } }

    // MARK: - Files

    private func watch() {
        try? store.createDirectory()
        let descriptor = open(store.directoryURL.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: .write, queue: .main
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
    }

    private func reload() {
        let known = Set(comps.map(\.id))
        let fresh = store.list()
        guard fresh != comps else { return }
        comps = fresh
        // Show what Claude just saved, but never interrupt an edit.
        if draft == nil, let new = fresh.first(where: { !known.contains($0.id) }) {
            selectedID = new.id
        }
    }

    /// False if it could not be saved; `problem` then says why.
    @discardableResult
    private func save(_ comp: Comp) -> Bool {
        do {
            try store.save(comp)
            problem = nil
        } catch {
            problem = "無法儲存陣容：\(error.localizedDescription)"
        }
        reload()
        return problem == nil
    }

    func delete(_ comp: Comp) {
        do {
            try store.moveToTrash(comp.id)
            problem = nil
            if selectedID == comp.id { selectedID = nil }
            if draft?.id == comp.id { cancelEditing() }
        } catch {
            problem = "無法刪除陣容：\(error.localizedDescription)"
        }
        reload()
    }

    func dismissProblem() { problem = nil }

    /// The user has checked what Claude wasn't sure about.
    func confirmUnsure(_ comp: Comp) {
        var comp = comp
        comp.unsure = []
        save(comp)
    }

    // MARK: - Editing

    func startEditing(_ comp: Comp) {
        draft = comp
        movingUnitID = nil
    }

    func cancelEditing() {
        draft = nil
        movingUnitID = nil
    }

    var canFinishEditing: Bool {
        guard let draft else { return false }
        return !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func finishEditing() {
        guard canFinishEditing, var comp = draft else { return }
        comp.tidy()
        if comp != comps.first(where: { $0.id == comp.id }) {
            comp.updatedAt = Date()
            // Keep the edit open rather than lose it.
            guard save(comp) else { return }
        }
        cancelEditing()
    }

    func edit(_ change: (inout Comp) -> Void) {
        guard var comp = draft else { return }
        change(&comp)
        if comp != draft { draft = comp }
    }

    /// Adds a champion on the first free hex, from the back row.
    func addUnit(_ championID: String) {
        edit { comp in
            let free = HexPosition.all.reversed().first { comp.unit(at: $0) == nil }
            comp.units.append(CompUnit(championId: championID, position: free))
        }
    }

    // MARK: - Board

    /// Clicking a unit picks it up; clicking a hex then puts it down.
    func tapHex(_ position: HexPosition) {
        let occupant = draft?.unit(at: position)?.id
        if let moving = movingUnitID {
            if moving != occupant { edit { $0.move(moving, to: position) } }
            movingUnitID = nil
        } else {
            movingUnitID = occupant
        }
    }

    func pickUp(_ unitID: UUID) {
        movingUnitID = movingUnitID == unitID ? nil : unitID
    }

    func drop(_ unitID: UUID, on position: HexPosition?) {
        movingUnitID = nil
        guard let position else { return }
        edit { $0.move(unitID, to: position) }
    }
}

// MARK: - Names

extension CompLibrary {
    func championName(_ id: String) -> String {
        catalog?.championName(id) ?? RiotNames.plainName(id)
    }

    func itemName(_ id: String) -> String {
        catalog?.itemName(id) ?? RiotNames.plainName(id)
    }

    /// "柔依 2 星：藍Buff、寶石手套"
    func describe(_ unit: CompUnit) -> String {
        let stars = unit.stars.map { " \($0) 星" } ?? ""
        let items = unit.items.isEmpty ? "" : "：" + unit.items.map { itemName($0) }.joined(separator: "、")
        return championName(unit.championId) + stars + items
    }
}
