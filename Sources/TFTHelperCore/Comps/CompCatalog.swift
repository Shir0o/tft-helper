import Foundation

/// The champions, summoned units and items a comp can use, found by English name, Taiwan name
/// or Riot's ID.
public struct CompCatalog: Sendable {
    public struct Entry: Identifiable, Hashable, Sendable {
        public let id: String
        public let name: String
        public let nameZh: String
        /// Nil for items and summoned units.
        public let cost: Int?
    }

    public enum Match: Equatable, Sendable {
        case found(Entry)
        /// Several entries have this name, such as the two Akali.
        case ambiguous([Entry])
        /// Nothing has this name; these come closest.
        case unknown([Entry])
    }

    /// The patch of the bundled data, such as "16.24.1".
    public let patch: String
    /// Everyone who can stand on the board: champions by cost and name, then
    /// the units that traits summon.
    public let champions: [Entry]
    public let items: [Entry]
    /// The items that others are made from.
    public let components: [Entry]

    private let championsByID: [String: TFTChampion]
    private let summonsByID: [String: TFTSummon]
    private let traitsBySummon: [String: TFTTrait]
    private let itemsByID: [String: Entry]
    private let championIndex: [String: [Entry]]
    private let itemIndex: [String: [Entry]]

    public static func loadBundled() throws -> CompCatalog {
        CompCatalog(try SetData.loadBundled(), itemNames: try SetData.loadBundledItemNames())
    }

    init(_ data: SetData, itemNames: [String: String]) {
        var championKeys: [(String, Entry)] = []
        var champions: [Entry] = []
        for champion in data.champions {
            // Two champions can share a name; their first trait tells them apart.
            let isShared = data.champions.filter { $0.name == champion.name }.count > 1
            let trait = isShared ? champion.traits.first.flatMap(data.trait(id:)) : nil
            let entry = Entry(
                id: champion.id,
                name: trait.map { "\(champion.name) (\($0.name))" } ?? champion.name,
                nameZh: trait.map { "\(champion.nameZh)（\($0.nameZh)）" } ?? champion.nameZh,
                cost: champion.cost
            )
            champions.append(entry)
            for key in [champion.id, champion.name, champion.nameZh, entry.name, entry.nameZh] {
                championKeys.append((Self.key(key), entry))
            }
        }

        var summons: [Entry] = []
        for summon in data.summons {
            let entry = Entry(id: summon.id, name: summon.name, nameZh: summon.nameZh, cost: nil)
            summons.append(entry)
            // Without its prefix the ID is also a spelling in use: "Ukelele".
            let shortID = String(summon.id.split(separator: "_").last ?? "")
            championKeys += [summon.id, shortID, summon.name, summon.nameZh].map { (Self.key($0), entry) }
        }

        var itemKeys: [(String, Entry)] = []
        var items: [Entry] = []
        for (id, nameZh) in itemNames where Self.isHeldByChampions(id) {
            let trait = Self.emblemTrait(id, nameZh: nameZh, in: data.traits)
            let entry = Entry(
                id: id, name: trait.map { "\($0.name) Emblem" } ?? Self.englishName(id), nameZh: nameZh, cost: nil
            )
            items.append(entry)
            var keys = [id, entry.name, nameZh].map(Self.key)
            if let trait { keys.append(Self.key(trait.nameZh + "徽章")) }
            // "Mittens" for "Artifact Mittens", "Radiant Bloodthirster" for "Bloodthirster Radiant".
            for key in keys {
                if key.hasPrefix("artifact") { keys.append(String(key.dropFirst("artifact".count))) }
                if key.hasPrefix("radiant") { keys.append(String(key.dropFirst("radiant".count)) + "radiant") }
            }
            itemKeys += keys.map { ($0, entry) }
        }

        patch = data.patch
        self.champions = champions.sorted { ($0.cost ?? 0, $0.name) < ($1.cost ?? 0, $1.name) } + summons
        self.items = items.sorted { $0.name < $1.name }
        components = self.items.filter { $0.id.contains("_Component_") }
        championsByID = Dictionary(data.champions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        summonsByID = Dictionary(data.summons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        traitsBySummon = summonsByID.compactMapValues { data.trait(id: $0.trait) }
        itemsByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        championIndex = Self.index(championKeys)
        itemIndex = Self.index(itemKeys)
    }

    // MARK: - By ID

    public func champion(id: String) -> TFTChampion? { championsByID[id] }

    /// The trait that summons this unit; nil for a champion.
    public func summoningTrait(of id: String) -> TFTTrait? { traitsBySummon[id] }

    /// The Taiwan name, or a readable name for an ID that isn't bundled.
    public func championName(_ id: String) -> String {
        championsByID[id]?.nameZh ?? summonsByID[id]?.nameZh ?? RiotNames.plainName(id)
    }

    public func itemName(_ id: String) -> String {
        itemsByID[id]?.nameZh ?? RiotNames.plainName(id)
    }

    // MARK: - By name

    public func findChampion(_ name: String) -> Match { Self.find(name, in: championIndex) }

    public func findItem(_ name: String) -> Match { Self.find(name, in: itemIndex) }

    /// For the search fields: part of either name.
    public static func filter(_ entries: [Entry], by query: String) -> [Entry] {
        let query = key(query)
        guard !query.isEmpty else { return entries }
        return entries.filter { key($0.name).contains(query) || key($0.nameZh).contains(query) }
    }

    private static func find(_ name: String, in index: [String: [Entry]]) -> Match {
        let wanted = key(name)
        if let entries = index[wanted] {
            return entries.count == 1 ? .found(entries[0]) : .ambiguous(entries)
        }
        guard !wanted.isEmpty else { return .unknown([]) }
        var closest: [(entry: Entry, distance: Int)] = []
        for (key, entries) in index {
            let distance = key.contains(wanted) || (key.count > 1 && wanted.contains(key))
                ? 1 : editDistance(wanted, key)
            guard distance <= max(1, wanted.count / 3) else { continue }
            closest += entries.map { ($0, distance) }
        }
        var seen: Set<String> = []
        let names = closest
            .sorted { ($0.distance, $0.entry.name) < ($1.distance, $1.entry.name) }
            .filter { seen.insert($0.entry.id).inserted }
        return .unknown(names.prefix(5).map(\.entry))
    }

    // MARK: - Keys

    private static func index(_ pairs: [(String, Entry)]) -> [String: [Entry]] {
        var result: [String: [Entry]] = [:]
        for (key, entry) in pairs where !(result[key]?.contains(entry) ?? false) {
            result[key, default: []].append(entry)
        }
        return result
    }

    /// Letters and digits only, without Riot's prefixes and set number, so
    /// "K'Sante", "KSante" and "DA_KSante19" are the same.
    static func key(_ text: String) -> String {
        words(text).joined().lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func words(_ text: String) -> [String] {
        guard text.contains("_") else { return [text] }
        var words = text.split(separator: "_").map(String.init)
        while words.count > 1, ["DA", "TFT", "Item", "Component"].contains(words[0]) { words.removeFirst() }
        return words
            .map { $0.replacingOccurrences(of: "[0-9]+$", with: "", options: .regularExpression) }
            .filter { !$0.isEmpty }
    }

    /// "DA_ArchangelsStaffRadiant" to "Radiant Archangels Staff".
    private static func englishName(_ id: String) -> String {
        let name = RiotNames.plainName(words(id).joined(separator: "_"))
        guard name.hasSuffix(" Radiant") else { return name }
        return "Radiant " + name.dropLast(" Radiant".count)
    }

    /// Leaves out what is used up or opened rather than held.
    private static func isHeldByChampions(_ id: String) -> Bool {
        !["Consumable", "ItemChest", "QuestItem", "Reforger", "MasterworkUpgrade", "ScissorSalvager", "Encore"]
            .contains { id.contains($0) }
    }

    /// Emblems have their trait's internal name, which can differ from what the
    /// game calls the trait: "DA_Mosher19_Emblem" is the Slayer Emblem.
    private static func emblemTrait(_ id: String, nameZh: String, in traits: [TFTTrait]) -> TFTTrait? {
        guard id.contains("Emblem") else { return nil }
        let traitID = id.replacingOccurrences(of: "_Emblem", with: "").lowercased()
        return traits.first { $0.id.lowercased() == traitID }
            ?? traits.first { $0.nameZh + "徽章" == nameZh }
    }

    /// Levenshtein distance.
    private static func editDistance(_ first: String, _ second: String) -> Int {
        let first = Array(first), second = Array(second)
        var row = Array(0...second.count)
        for i in 0..<first.count {
            var diagonal = row[0]
            row[0] = i + 1
            for j in 0..<second.count {
                let cost = min(row[j] + 1, row[j + 1] + 1, diagonal + (first[i] == second[j] ? 0 : 1))
                diagonal = row[j + 1]
                row[j + 1] = cost
            }
        }
        return row[second.count]
    }
}
