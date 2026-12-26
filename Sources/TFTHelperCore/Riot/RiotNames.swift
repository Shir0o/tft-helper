import Foundation

/// Finds the bundled champion, trait or item name for an ID from Riot's match data, which
/// may be written differently ("TFT19_Ahri", "DA_19_Ahri", "DA_Ahri19").
public struct RiotNames: Sendable {
    private let setNumber: Int
    private let champions: [String: TFTChampion]
    private let traits: [String: TFTTrait]
    private let items: [String: String]

    public init(_ setData: SetData) {
        // Without the file, items fall back to their English names.
        self.init(setData, itemNames: (try? SetData.loadBundledItemNames()) ?? [:])
    }

    init(_ setData: SetData, itemNames: [String: String]) {
        setNumber = setData.setNumber
        let number = setData.setNumber
        champions = Self.index(setData.champions, id: \.id, name: \.name, setNumber: number)
        traits = Self.index(setData.traits, id: \.id, name: \.name, setNumber: number)
        items = Dictionary(
            itemNames.map { (Self.itemKey($0.key, setNumber: number), $0.value) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    public func champion(_ id: String) -> TFTChampion? {
        champions[Self.key(id, setNumber: setNumber)]
    }

    public func trait(_ id: String) -> TFTTrait? {
        traits[Self.key(id, setNumber: setNumber)]
    }

    /// The official Taiwan name of an item, or its readable English name when
    /// it isn't bundled.
    public func item(_ id: String) -> String {
        items[Self.itemKey(id, setNumber: setNumber)] ?? Self.plainName(id)
    }

    /// Items Riot renamed or replaced while keeping the old internal name.
    static let renamedItems = [
        "guardianangel": "edgeofnight",
        "madredsbloodrazor": "giantslayer",
        "unstableconcoction": "handofjustice",
        "rapidfirecannon": "redbuff",
        "redemption": "spiritvisage",
        "powergauntlet": "strikersflail",
        "statikkshiv": "voidstaff",
        "frozenheart": "protectorsvow",
        "nightharvester": "steadfastheart",
        "leviathan": "nashorstooth",
        "spectralgauntlet": "evenshroud",
        "runaanshurricane": "krakensfury",
        "trapclaw": "strikersflail",
        "seraphsembrace": "bluebuff",
        "forceofnature": "tacticianscrown",
        "tacticiansscepter": "tacticiansshield"
    ]

    /// A readable name for anything not bundled: "TFT_Item_InfinityEdge"
    /// becomes "Infinity Edge".
    public static func plainName(_ id: String) -> String {
        var words = id.split(separator: "_").map(String.init)
        while words.count > 1, isPrefix(words[0]) { words.removeFirst() }
        let spaced = words.map(splitWords).joined(separator: " ")
        let name = spaced.replacingOccurrences(of: "[0-9]+$", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? id : name
    }

    /// "5-3" for 26. Stage 1 has four rounds and every later stage seven;
    /// Riot documents 2-1 as 5.
    public static func round(_ lastRound: Int) -> String? {
        guard lastRound > 0 else { return nil }
        if lastRound < 5 { return "1-\(lastRound)" }
        return "\((lastRound - 5) / 7 + 2)-\((lastRound - 5) % 7 + 1)"
    }

    // MARK: - Matching

    /// By ID first, then by English name where only one entry has that name.
    private static func index<Item>(
        _ items: [Item], id: KeyPath<Item, String>, name: KeyPath<Item, String>, setNumber: Int
    ) -> [String: Item] {
        var result = Dictionary(grouping: items) { key($0[keyPath: name], setNumber: setNumber) }
            .compactMapValues { $0.count == 1 ? $0[0] : nil }
        for item in items {
            result[key(item[keyPath: id], setNumber: setNumber)] = item
        }
        return result
    }

    /// Lower case letters and digits only, without "TFT", "DA" and this set's
    /// number. Another set's number stays, so its units don't match.
    private static func key(_ id: String, setNumber: Int) -> String {
        let number = String(setNumber)
        var words = id.split(separator: "_").map { $0.lowercased() }
        if words.count > 1, ["da", "tft", "tft\(number)", "set\(number)"].contains(words[0]) { words.removeFirst() }
        return words
            .map { $0.hasSuffix(number) ? String($0.dropLast(number.count)) : $0 }
            .joined()
            .filter { $0.isLetter || $0.isNumber }
    }

    /// Like `key`, but items keep their name from set to set, so any set's
    /// prefix is dropped: "TFT5_Item_DeathbladeRadiant", "DA_DeathbladeRadiant".
    private static func itemKey(_ id: String, setNumber: Int) -> String {
        var words = id.split(separator: "_").map { $0.lowercased() }
        while words.count > 1, isPrefix(words[0]) || words[0] == "component" { words.removeFirst() }
        var key = words
            .map { $0.count > 2 && $0.hasSuffix(String(setNumber)) ? String($0.dropLast(String(setNumber).count)) : $0 }
            .joined()
            .filter { $0.isLetter || $0.isNumber }
        if key.hasSuffix("emblemitem") { key.removeLast("item".count) }
        // Older IDs call Sunfire Cape "RedBuff"; the current Red Buff is "DA_RedBuff".
        if id.lowercased().hasPrefix("tft"), key.hasPrefix("redbuff") {
            key = "sunfirecape" + key.dropFirst("redbuff".count)
        }
        let suffix = key.hasSuffix("radiant") ? "radiant" : ""
        return renamedItems[String(key.dropLast(suffix.count))].map { $0 + suffix } ?? key
    }

    private static func isPrefix(_ word: String) -> Bool {
        word.range(of: "^(TFT[0-9]*|DA|Set[0-9]+|Item|[0-9]+)$", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// "InfinityEdge" to "Infinity Edge" and "BFSword" to "BF Sword".
    private static func splitWords(_ text: String) -> String {
        text.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression)
            .replacingOccurrences(of: "([A-Z])([A-Z][a-z])", with: "$1 $2", options: .regularExpression)
    }
}
