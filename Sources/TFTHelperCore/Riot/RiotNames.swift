import Foundation

/// Finds the bundled champion or trait for an ID from Riot's match data, which
/// may be written differently ("TFT19_Ahri", "DA_19_Ahri", "DA_Ahri19").
public struct RiotNames: Sendable {
    private let setNumber: Int
    private let champions: [String: TFTChampion]
    private let traits: [String: TFTTrait]

    public init(_ setData: SetData) {
        setNumber = setData.setNumber
        let number = setData.setNumber
        champions = Self.index(setData.champions, id: \.id, name: \.name, setNumber: number)
        traits = Self.index(setData.traits, id: \.id, name: \.name, setNumber: number)
    }

    public func champion(_ id: String) -> TFTChampion? {
        champions[Self.key(id, setNumber: setNumber)]
    }

    public func trait(_ id: String) -> TFTTrait? {
        traits[Self.key(id, setNumber: setNumber)]
    }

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

    private static func isPrefix(_ word: String) -> Bool {
        word.range(of: "^(TFT[0-9]*|DA|Set[0-9]+|Item|[0-9]+)$", options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// "InfinityEdge" to "Infinity Edge" and "BFSword" to "BF Sword".
    private static func splitWords(_ text: String) -> String {
        text.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression)
            .replacingOccurrences(of: "([A-Z])([A-Z][a-z])", with: "$1 $2", options: .regularExpression)
    }
}
