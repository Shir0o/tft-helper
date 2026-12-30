import Foundation

/// A board hex. Row 0 is the front row and column 0 the leftmost hex; odd rows
/// sit half a hex to the right.
public struct HexPosition: Codable, Hashable, Sendable {
    public let row: Int
    public let col: Int

    public init(row: Int, col: Int) {
        self.row = row
        self.col = col
    }

    public static let rows = 4
    public static let cols = 7

    /// Every hex, row by row.
    public static let all: [HexPosition] = (0..<rows).flatMap { row in
        (0..<cols).map { HexPosition(row: row, col: $0) }
    }

    public var isOnBoard: Bool {
        (0..<Self.rows).contains(row) && (0..<Self.cols).contains(col)
    }
}

/// One champion in a saved comp.
public struct CompUnit: Codable, Identifiable, Hashable, Sendable {
    public static let maxItems = 3
    public static let maxStars = 3

    public var id: UUID
    public var championId: String
    /// Nil when the source showed no position.
    public var position: HexPosition?
    /// The star level to aim for, if the source gave one.
    public var stars: Int?
    /// Item ids, most important first.
    public var items: [String]

    public init(
        id: UUID = UUID(),
        championId: String,
        position: HexPosition? = nil,
        stars: Int? = nil,
        items: [String] = []
    ) {
        self.id = id
        self.championId = championId
        self.position = position
        self.stars = stars
        self.items = items
    }
}

/// One step of a comp's item priority: which item, and for whom.
public struct CompItemStep: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var itemId: String
    public var championId: String?

    public init(id: UUID = UUID(), itemId: String, championId: String? = nil) {
        self.id = id
        self.itemId = itemId
        self.championId = championId
    }
}

/// The kinds comp guides sort augments into, to say which to look for first.
public enum AugmentType: String, Codable, CaseIterable, Identifiable, Sendable {
    case econ, items, combat

    public var id: Self { self }

    public var nameZh: String {
        switch self {
        case .econ: "經濟"
        case .items: "裝備"
        case .combat: "戰鬥"
        }
    }

    /// By English or Taiwan name.
    public init?(name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let type = Self.allCases.first(where: { $0.rawValue == name || $0.nameZh == name }) else { return nil }
        self = type
    }
}

/// An augment the source recommends, by the name it gives: the app has no list
/// of augments to check it against.
public struct CompAugment: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String

    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

/// A comp saved as a reference: who, where, which items first and which
/// augments. It never changes with the match being played. New fields must be
/// optional, so files from older versions still load.
public struct Comp: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var units: [CompUnit]
    /// Most important first.
    public var itemPriority: [CompItemStep]
    // Optional because files from older versions don't have them.
    private var savedComponentPriority: [CompItemStep]?
    private var savedAugments: [CompAugment]?
    private var savedAugmentTypes: [AugmentType]?
    public var notes: String
    /// Where the comp came from, such as a site or a player.
    public var source: String?
    public var patch: String?
    /// What Claude could not read for sure, for the user to check.
    public var unsure: [String]
    public let createdAt: Date
    public var updatedAt: Date

    /// Which item components to take first, for nobody in particular.
    public var componentPriority: [CompItemStep] {
        get { savedComponentPriority ?? [] }
        set { savedComponentPriority = newValue.isEmpty ? nil : newValue }
    }

    /// Recommended augments, best first.
    public var augments: [CompAugment] {
        get { savedAugments ?? [] }
        set { savedAugments = newValue.isEmpty ? nil : newValue }
    }

    /// Which type of augment to look for first. Each type at most once.
    public var augmentTypes: [AugmentType] {
        get { savedAugmentTypes ?? [] }
        set { savedAugmentTypes = newValue.isEmpty ? nil : newValue }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, units, itemPriority, notes, source, patch, unsure, createdAt, updatedAt
        case savedComponentPriority = "componentPriority"
        case savedAugments = "augments"
        case savedAugmentTypes = "augmentTypes"
    }

    public init(
        id: UUID = UUID(),
        name: String,
        units: [CompUnit] = [],
        itemPriority: [CompItemStep] = [],
        componentPriority: [CompItemStep] = [],
        augments: [CompAugment] = [],
        augmentTypes: [AugmentType] = [],
        notes: String = "",
        source: String? = nil,
        patch: String? = nil,
        unsure: [String] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.units = units
        self.itemPriority = itemPriority
        self.notes = notes
        self.source = source
        self.patch = patch
        self.unsure = unsure
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.componentPriority = componentPriority
        self.augments = augments
        self.augmentTypes = augmentTypes
    }

    // MARK: - Reading

    public func unit(at position: HexPosition) -> CompUnit? {
        units.first { $0.position == position }
    }

    // MARK: - Editing

    /// Moves a unit to a hex. Whoever stands there takes the unit's old place.
    public mutating func move(_ unitID: UUID, to position: HexPosition) {
        guard position.isOnBoard, let index = units.firstIndex(where: { $0.id == unitID }) else { return }
        if let other = units.firstIndex(where: { $0.position == position }), other != index {
            units[other].position = units[index].position
        }
        units[index].position = position
    }

    /// Removes a unit, and the champion's item steps once nobody else is that champion.
    public mutating func remove(_ unitID: UUID) {
        guard let index = units.firstIndex(where: { $0.id == unitID }) else { return }
        let champion = units.remove(at: index).championId
        if !units.contains(where: { $0.championId == champion }) {
            itemPriority.removeAll { $0.championId == champion }
        }
    }

    /// Changes who a unit is. Its item steps follow, unless another unit is
    /// still the old champion.
    public mutating func setChampion(_ championID: String, of unitID: UUID) {
        guard let index = units.firstIndex(where: { $0.id == unitID }) else { return }
        let old = units[index].championId
        units[index].championId = championID
        guard !units.contains(where: { $0.championId == old }) else { return }
        for step in itemPriority.indices where itemPriority[step].championId == old {
            itemPriority[step].championId = championID
        }
    }

    /// Trims the name and the augments, and drops augments left empty.
    public mutating func tidy() {
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        augments = augments.compactMap { augment in
            let name = augment.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : CompAugment(id: augment.id, name: name)
        }
    }
}

extension Array where Element: Identifiable {
    /// Moves an element up (-1) or down (1), unless it is already at that end.
    public mutating func move(_ id: Element.ID, by offset: Int) {
        guard let index = firstIndex(where: { $0.id == id }), indices.contains(index + offset) else { return }
        swapAt(index, index + offset)
    }
}
