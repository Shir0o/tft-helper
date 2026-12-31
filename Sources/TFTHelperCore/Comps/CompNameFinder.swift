import Foundation

/// Finds champions, summoned units and items by name in a comp's notes, so
/// each can be shown with its icon.
public struct CompNameFinder: Sendable {
    public enum Target: Hashable, Sendable {
        case champion(String)
        case item(String)
    }

    public enum Piece: Equatable, Sendable {
        case text(String)
        /// The name as it is written in the text, and what it stands for.
        case name(String, Target)
    }

    private struct Name: Sendable {
        let characters: [Character]
        var targets: [Target]
    }

    /// By first character, longest first, so 聖光藍Buff isn't read as 藍Buff.
    private let names: [Character: [Name]]

    public init(catalog: CompCatalog) {
        var targets: [String: [Target]] = [:]
        func add(_ name: String, _ target: Target) {
            guard !name.isEmpty, !(targets[name]?.contains(target) ?? false) else { return }
            targets[name, default: []].append(target)
        }
        for entry in catalog.champions {
            add(entry.name, .champion(entry.id))
            add(entry.nameZh, .champion(entry.id))
            // The name alone, for champions who share it.
            if let champion = catalog.champion(id: entry.id) {
                add(champion.name, .champion(entry.id))
                add(champion.nameZh, .champion(entry.id))
            }
        }
        for entry in catalog.items {
            add(entry.name, .item(entry.id))
            add(entry.nameZh, .item(entry.id))
        }
        let all = targets.map { Name(characters: Array($0.key), targets: $0.value) }
        names = Dictionary(grouping: all) { $0.characters[0] }
            .mapValues { $0.sorted { $0.characters.count > $1.characters.count } }
    }

    /// The whole text in order; joining the pieces gives it back unchanged.
    public func pieces(in text: String, of comp: Comp) -> [Piece] {
        let champions = Set(
            (comp.units + comp.earlyUnits).map(\.championId) + (comp.lateUnits + comp.flexUnits).map(\.championId)
        )
        let characters = Array(text)
        var pieces: [Piece] = []
        var plain = ""
        var index = 0
        while index < characters.count {
            if let (length, target) = name(at: index, in: characters, champions: champions) {
                if !plain.isEmpty { pieces.append(.text(plain)) }
                plain = ""
                pieces.append(.name(String(characters[index..<(index + length)]), target))
                index += length
            } else {
                plain.append(characters[index])
                index += 1
            }
        }
        if !plain.isEmpty { pieces.append(.text(plain)) }
        return pieces
    }

    private func name(
        at index: Int, in text: [Character], champions: Set<String>
    ) -> (length: Int, target: Target)? {
        for name in names[text[index]] ?? [] {
            let end = index + name.characters.count
            guard end <= text.count, text[index..<end].elementsEqual(name.characters),
                  !Self.splitsWord(text, at: index), !Self.splitsWord(text, at: end),
                  let target = target(of: name, champions: champions) else { continue }
            return (name.characters.count, target)
        }
        return nil
    }

    /// Never a guess: a name several champions share, and a name of one
    /// character, which is also an ordinary word (關), count only for a champion of the comp.
    private func target(of name: Name, champions: Set<String>) -> Target? {
        if name.targets.count == 1, name.characters.count > 1 { return name.targets[0] }
        let own = name.targets.filter { target in
            guard case .champion(let id) = target else { return false }
            return champions.contains(id)
        }
        return own.count == 1 ? own[0] : nil
    }

    /// Whether a Latin word or number goes on across this place, as in "Vision" after "Vi".
    private static func splitsWord(_ text: [Character], at index: Int) -> Bool {
        guard index > 0, index < text.count else { return false }
        return isLatin(text[index - 1]) && isLatin(text[index])
    }

    private static func isLatin(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber)
    }
}
