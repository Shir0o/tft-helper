import Foundation
import Observation
import TFTHelperCore

/// Everything the trait builder shows and changes. It knows nothing about
/// recording, so the recording clock never redraws the builder.
@MainActor
@Observable
final class BuilderStore {
    /// Champion costs that exist in the set, in filter order.
    static let costs = [1, 2, 3, 4, 5, 7]

    private(set) var data: SetData?
    private(set) var loadError: String?
    private(set) var team = Team()

    /// nil means every cost.
    private(set) var costFilter: Int?
    /// nil means every trait.
    private(set) var traitFilter: String?
    var query = ""
    private(set) var isEditingCollab = false
    private(set) var isPositioning = false
    /// Champion picked up on the positioning board, waiting for a hex.
    private(set) var boardSelection: String?

    @ObservationIgnored private var lastDragEnd = Date.distantPast
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let loader: () throws -> SetData
    @ObservationIgnored private var searchKeys: [String: String] = [:]

    private static let teamKey = "builderTeam"

    init(
        defaults: UserDefaults = .standard,
        loader: @escaping () throws -> SetData = { try SetData.loadBundled() }
    ) {
        self.defaults = defaults
        self.loader = loader
        load()
    }

    func load() {
        do {
            let loaded = try loader()
            guard !loaded.champions.isEmpty, !loaded.traits.isEmpty else {
                loadError = "賽季資料是空的。"
                return
            }
            searchKeys = Dictionary(
                loaded.champions.map { ($0.id, Self.searchKey($0.nameZh) + "\n" + Self.searchKey($0.name)) },
                uniquingKeysWith: { first, _ in first }
            )
            var saved = Team()
            if let json = defaults.data(forKey: Self.teamKey),
               let decoded = try? JSONDecoder().decode(Team.self, from: json) {
                saved = decoded
            }
            saved.sanitize(for: loaded)
            team = saved
            loadError = nil
            data = loaded
        } catch {
            loadError = error.localizedDescription
        }
    }

    // MARK: - Reading

    var roster: [TFTChampion] { data?.sortedTeam(team) ?? [] }
    var traitCounts: [TraitCount] { data?.traitCounts(for: team) ?? [] }
    var totalCost: Int { roster.reduce(0) { $0 + $1.cost } }
    var collabChampions: [TFTChampion] { team.collab.compactMap { data?.champion(id: $0) } }
    var selectedTrait: TFTTrait? { traitFilter.flatMap { data?.trait(id: $0) } }
    var canClear: Bool { !team.positions.isEmpty || !team.emblems.isEmpty }
    var hasFilters: Bool { costFilter != nil || traitFilter != nil || !query.isEmpty }

    /// Free places to draw after the champions. Not `size - count`, because
    /// Baron Nashor takes two and Sona none.
    var emptySlots: Int { max(0, team.size - team.slotsUsed) }

    var canShrink: Bool { team.size > max(Team.minSize, team.slotsUsed) }
    var canGrow: Bool { team.size < Team.maxSize }

    /// Champions on the team whose star level feeds K/DA.
    var starCountedMembers: [TFTChampion] {
        roster.filter {
            $0.traits.contains(SetData.starCountedTraitID)
                || ($0.id == Team.sonaID && team.sonaBand == SetData.starCountedTraitID)
        }
    }

    var hasSona: Bool { team.contains(Team.sonaID) }

    var pool: [TFTChampion] {
        guard let data else { return [] }
        let filtered = data.champions(cost: costFilter, traitID: traitFilter, collab: team.collab)
        let needle = Self.searchKey(query)
        guard !needle.isEmpty else { return filtered }
        return filtered.filter { searchKeys[$0.id]?.contains(needle) == true }
    }

    /// Whether the pool shows this champion as picked, in the current mode.
    func isPicked(_ id: String) -> Bool {
        isEditingCollab ? team.collab.contains(id) : team.contains(id)
    }

    /// Whether clicking the champion in the pool would do something.
    func canPick(_ id: String) -> Bool {
        if isPicked(id) { return true }
        return isEditingCollab ? team.collab.count < Team.maxCollab : team.hasRoom(for: id)
    }

    /// One line under the filters saying what a click does right now.
    var hint: String {
        if isEditingCollab {
            return team.collab.count >= Team.maxCollab
                ? "已選滿 \(Team.maxCollab) 位合作英雄，先取消一位"
                : "點選本局的合作英雄（最多 \(Team.maxCollab) 位）"
        }
        if boardSelection != nil { return "點格子移動，或點另一位英雄交換" }
        if isPositioning { return "點棋盤上的英雄，再點要放的格子" }
        if team.isFull {
            return canGrow ? "人口已滿，先移除一位英雄或提高人口" : "人口已滿，先移除一位英雄"
        }
        return "點英雄加入或移除"
    }

    // MARK: - Descriptions

    func traitNames(_ champion: TFTChampion) -> String {
        champion.traits.compactMap { data?.trait(id: $0)?.nameZh }.joined(separator: "、")
    }

    /// Tooltip and spoken text. Lists the traits, which is also what tells the
    /// two champions named 阿卡莉 apart.
    func describe(_ champion: TFTChampion) -> String {
        var text = "\(champion.nameZh)，\(champion.cost) 費"
        let slots = Team.slots(for: champion.id)
        if slots == 0 { text += "，不佔人口" }
        if slots > 1 { text += "，佔 \(slots) 個人口" }
        let traits = traitNames(champion)
        if !traits.isEmpty { text += "，羈絆：\(traits)" }
        return text
    }

    // MARK: - Team

    func resize(by delta: Int) {
        change { $0.setSize($0.size + delta) }
    }

    func clear() {
        boardSelection = nil
        change { $0.clear() }
    }

    func remove(_ id: String) {
        boardSelection = nil
        change { $0.remove(id) }
    }

    /// A click on a champion in the pool.
    func pick(_ id: String) {
        guard canPick(id) else { return }
        if isEditingCollab {
            change { $0.toggleCollab(id) }
        } else {
            if team.contains(id) { boardSelection = nil }
            change { $0.toggle(id) }
        }
    }

    func setStars(_ id: String, _ stars: Int) {
        change { $0.setStars(id, stars) }
    }

    func setSonaBand(_ id: String?) {
        change { $0.setSonaBand(id) }
    }

    func changeEmblems(by delta: Int) {
        guard let trait = selectedTrait, trait.hasEmblem else { return }
        let count = team.emblems[trait.id] ?? 0
        change { $0.setEmblems(trait.id, count + delta) }
    }

    // MARK: - Filters and modes

    func filter(cost: Int?) {
        costFilter = cost
    }

    func filter(trait id: String?) {
        traitFilter = id
        isEditingCollab = false
    }

    /// A click on a trait in the list: shows its champions, or everyone again.
    func toggleTrait(_ id: String) {
        traitFilter = traitFilter == id ? nil : id
        costFilter = nil
        query = ""
        isEditingCollab = false
    }

    func clearFilters() {
        costFilter = nil
        traitFilter = nil
        query = ""
    }

    func toggleCollabEditing() {
        isEditingCollab.toggle()
        traitFilter = nil
        boardSelection = nil
    }

    func togglePositioning() {
        isPositioning.toggle()
        isEditingCollab = false
        boardSelection = nil
    }

    // MARK: - Board

    /// A click on a hex: pick up, put down, move, or swap.
    func tapHex(_ hex: HexPosition, occupant: String?) {
        // Letting go after a drag can also count as a click on the champion.
        guard Date().timeIntervalSince(lastDragEnd) > 0.3 else { return }
        guard let selected = boardSelection else {
            boardSelection = occupant
            return
        }
        boardSelection = nil
        if selected != occupant { move(selected, to: hex) }
    }

    /// The end of a drag, on a hex or outside the board.
    func drop(_ id: String, on hex: HexPosition?) {
        lastDragEnd = Date()
        if let hex { move(id, to: hex) } else { boardSelection = nil }
    }

    func move(_ id: String, to hex: HexPosition) {
        boardSelection = nil
        change { $0.move(id, to: hex) }
    }

    // MARK: - Private

    private func change(_ body: (inout Team) -> Void) {
        var next = team
        body(&next)
        guard next != team else { return }
        team = next
        if let json = try? JSONEncoder().encode(next) {
            defaults.set(json, forKey: Self.teamKey)
        }
    }

    /// Lowercased letters and digits only, so "kaisa" finds "Kai'Sa".
    private static func searchKey(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }
}
