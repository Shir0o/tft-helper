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
    /// How many the comp needs. Only used for components.
    public var count: Int?

    public init(id: UUID = UUID(), itemId: String, championId: String? = nil, count: Int? = nil) {
        self.id = id
        self.itemId = itemId
        self.championId = championId
        self.count = count
    }
}

/// An item to use instead of the usual ones.
public struct CompAltItem: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var itemId: String
    /// Nil when the source doesn't say whose.
    public var championId: String?
    /// When to take it. Empty if the source doesn't say.
    public var when: String

    public init(id: UUID = UUID(), itemId: String, championId: String? = nil, when: String = "") {
        self.id = id
        self.itemId = itemId
        self.championId = championId
        self.when = when
    }
}

/// A champion who joins later or can stand in for another.
public struct CompSwap: Codable, Identifiable, Hashable, Sendable {
    public static let levels = 1...11

    public var id: UUID
    public var championId: String
    /// The level at which the champion joins; nil for one that can be swapped in at any time.
    public var level: Int?
    /// Who leaves. Nil when nobody has to, or the source doesn't say.
    public var replaces: String?
    public var items: [String]
    public var note: String

    public init(
        id: UUID = UUID(),
        championId: String,
        level: Int? = nil,
        replaces: String? = nil,
        items: [String] = [],
        note: String = ""
    ) {
        self.id = id
        self.championId = championId
        self.level = level
        self.replaces = replaces
        self.items = items
        self.note = note
    }
}

/// The kinds comp guides sort augments into, to say which to look for first.
public enum AugmentType: String, Codable, CaseIterable, Identifiable, Sendable {
    case econ, items, combat, emblem

    public var id: Self { self }

    public var nameZh: String {
        switch self {
        case .econ: "經濟"
        case .items: "裝備"
        case .combat: "戰鬥"
        case .emblem: "徽章"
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
/// augments. It never changes with the match being played. Files from older
/// versions lack the newer fields, so `init(from:)` must do without them.
public struct Comp: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var units: [CompUnit]
    /// Most important first.
    public var itemPriority: [CompItemStep]
    /// Which item components to take first, for nobody in particular.
    public var componentPriority: [CompItemStep]
    public var altItems: [CompAltItem]
    /// The board to open with. It has no positions.
    public var earlyUnits: [CompUnit]
    /// Who joins at a high level.
    public var lateUnits: [CompSwap]
    /// Who can stand in for another champion.
    public var flexUnits: [CompSwap]
    /// Recommended augments, best first.
    public var augments: [CompAugment]
    /// Which type of augment to look for first. Each type at most once.
    public var augmentTypes: [AugmentType]
    public var notes: String
    /// Where the comp came from, such as a site or a player.
    public var source: String?
    public var patch: String?
    /// What Claude could not read for sure, for the user to check.
    public var unsure: [String]
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        units: [CompUnit] = [],
        itemPriority: [CompItemStep] = [],
        componentPriority: [CompItemStep] = [],
        altItems: [CompAltItem] = [],
        earlyUnits: [CompUnit] = [],
        lateUnits: [CompSwap] = [],
        flexUnits: [CompSwap] = [],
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
        self.componentPriority = componentPriority
        self.altItems = altItems
        self.earlyUnits = earlyUnits
        self.lateUnits = lateUnits
        self.flexUnits = flexUnits
        self.augments = augments
        self.augmentTypes = augmentTypes
        self.notes = notes
        self.source = source
        self.patch = patch
        self.unsure = unsure
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        units = try values.decode([CompUnit].self, forKey: .units)
        itemPriority = try values.decode([CompItemStep].self, forKey: .itemPriority)
        notes = try values.decode(String.self, forKey: .notes)
        source = try values.decodeIfPresent(String.self, forKey: .source)
        patch = try values.decodeIfPresent(String.self, forKey: .patch)
        unsure = try values.decode([String].self, forKey: .unsure)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        // Newer than 1.1.0.
        augments = try values.decodeIfPresent([CompAugment].self, forKey: .augments) ?? []
        augmentTypes = try values.decodeIfPresent([AugmentType].self, forKey: .augmentTypes) ?? []
        componentPriority = try values.decodeIfPresent([CompItemStep].self, forKey: .componentPriority) ?? []
        altItems = try values.decodeIfPresent([CompAltItem].self, forKey: .altItems) ?? []
        earlyUnits = try values.decodeIfPresent([CompUnit].self, forKey: .earlyUnits) ?? []
        lateUnits = try values.decodeIfPresent([CompSwap].self, forKey: .lateUnits) ?? []
        flexUnits = try values.decodeIfPresent([CompSwap].self, forKey: .flexUnits) ?? []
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

    /// Removes a unit, and what is said about the champion's items once nobody else is that champion.
    public mutating func remove(_ unitID: UUID) {
        guard let index = units.firstIndex(where: { $0.id == unitID }) else { return }
        let champion = units.remove(at: index).championId
        if !units.contains(where: { $0.championId == champion }) {
            itemPriority.removeAll { $0.championId == champion }
            altItems.removeAll { $0.championId == champion }
            for index in lateUnits.indices where lateUnits[index].replaces == champion { lateUnits[index].replaces = nil }
            for index in flexUnits.indices where flexUnits[index].replaces == champion { flexUnits[index].replaces = nil }
        }
    }

    /// Changes who a unit is. Its items and swaps follow, unless another unit is
    /// still the old champion.
    public mutating func setChampion(_ championID: String, of unitID: UUID) {
        guard let index = units.firstIndex(where: { $0.id == unitID }) else { return }
        let old = units[index].championId
        units[index].championId = championID
        guard !units.contains(where: { $0.championId == old }) else { return }
        for step in itemPriority.indices where itemPriority[step].championId == old {
            itemPriority[step].championId = championID
        }
        for index in altItems.indices where altItems[index].championId == old { altItems[index].championId = championID }
        for index in lateUnits.indices where lateUnits[index].replaces == old { lateUnits[index].replaces = championID }
        for index in flexUnits.indices where flexUnits[index].replaces == old { flexUnits[index].replaces = championID }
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

    /// Changes one element, if it is still there.
    public mutating func update(_ id: Element.ID, _ change: (inout Element) -> Void) {
        guard let index = firstIndex(where: { $0.id == id }) else { return }
        change(&self[index])
    }
}
