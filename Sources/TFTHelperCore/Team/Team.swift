/// A board hex. Row 0 is the front row.
public struct HexPosition: Codable, Hashable, Sendable {
    public let row: Int
    public let col: Int

    public init(row: Int, col: Int) {
        self.row = row
        self.col = col
    }

    public static let rows = 4
    public static let cols = 7

    /// Every hex, row-major.
    public static let all: [HexPosition] = (0..<rows).flatMap { row in
        (0..<cols).map { HexPosition(row: row, col: $0) }
    }

    var isOnBoard: Bool {
        (0..<Self.rows).contains(row) && (0..<Self.cols).contains(col)
    }
}

/// The team being built. Saved as JSON; call `sanitize(for:)` after decoding.
public struct Team: Codable, Equatable, Sendable {
    public static let minSize = 1
    public static let maxSize = 10
    public static let maxCollab = 6
    public static let maxEmblems = 9
    public static let maxStars = 3
    public static let sonaID = "DA_Sona19"

    /// Team slots a champion uses: Baron Nashor takes two and Sona none.
    public static func slots(for championID: String) -> Int {
        switch championID {
        case "DA_BaronNashor19": return 2
        case sonaID: return 0
        default: return 1
        }
    }

    /// Champion id to hex. The keys are the team.
    public private(set) var positions: [String: HexPosition] = [:]
    /// Champion ids picked as this game's collaborators, in insertion order.
    public private(set) var collab: [String] = []
    /// Trait id to emblem count. No zero entries.
    public private(set) var emblems: [String: Int] = [:]
    /// Champion id to star level. Only 2 and 3 are stored; everyone else is 1 star.
    public private(set) var stars: [String: Int] = [:]
    /// The band trait Sona joins, picked by the player.
    public private(set) var sonaBand: String?
    /// Team size (人口).
    public private(set) var size = 8

    public init() {}

    public var slotsUsed: Int { positions.keys.reduce(0) { $0 + Self.slots(for: $1) } }

    public var isFull: Bool { slotsUsed >= size }

    /// Whether a champion not yet on the team fits in the remaining slots.
    public func hasRoom(for championID: String) -> Bool {
        slotsUsed + Self.slots(for: championID) <= size
    }

    public func starLevel(_ championID: String) -> Int { stars[championID] ?? 1 }

    /// Sets the star level (1 to 3) of a champion on the team.
    public mutating func setStars(_ championID: String, _ n: Int) {
        guard contains(championID) else { return }
        let clamped = min(max(n, 1), Self.maxStars)
        stars[championID] = clamped == 1 ? nil : clamped
    }

    /// Picks the band Sona joins, or nil for none. Kept only while Sona is on the team.
    public mutating func setSonaBand(_ traitID: String?) {
        guard contains(Self.sonaID) else { return }
        sonaBand = traitID
    }

    public func contains(_ championID: String) -> Bool {
        positions[championID] != nil
    }

    /// Adds the champion to the first free hex, or removes it. Returns false if it does not fit.
    @discardableResult
    public mutating func toggle(_ championID: String) -> Bool {
        if contains(championID) {
            remove(championID)
            return true
        }
        guard hasRoom(for: championID), let hex = firstFreeHex() else { return false }
        positions[championID] = hex
        return true
    }

    public mutating func remove(_ championID: String) {
        positions[championID] = nil
        stars[championID] = nil
        if championID == Self.sonaID { sonaBand = nil }
    }

    /// Moves a champion on the team, swapping with whoever is on the target hex.
    public mutating func move(_ championID: String, to target: HexPosition) {
        guard target.isOnBoard, let source = positions[championID] else { return }
        if let other = positions.first(where: { $0.value == target })?.key {
            positions[other] = source
        }
        positions[championID] = target
    }

    /// Returns false if the champion could not be added because there are already `maxCollab`.
    @discardableResult
    public mutating func toggleCollab(_ championID: String) -> Bool {
        if let index = collab.firstIndex(of: championID) {
            collab.remove(at: index)
            return true
        }
        guard collab.count < Self.maxCollab else { return false }
        collab.append(championID)
        return true
    }

    public mutating func setSize(_ n: Int) {
        size = min(max(n, Self.minSize, slotsUsed), Self.maxSize)
    }

    public mutating func setEmblems(_ traitID: String, _ n: Int) {
        let clamped = min(max(n, 0), Self.maxEmblems)
        emblems[traitID] = clamped == 0 ? nil : clamped
    }

    /// Empties champions, their stars and emblems; keeps collaborators and size.
    public mutating func clear() {
        positions = [:]
        stars = [:]
        sonaBand = nil
        emblems = [:]
    }

    /// Drops unknown ids and restores every invariant. A champion on a shared or
    /// off-board hex moves to a free one; champions beyond `maxSize` are dropped.
    public mutating func sanitize(for data: SetData) {
        let championIDs = Set(data.champions.map(\.id))
        let emblemTraitIDs = Set(data.traits.filter(\.hasEmblem).map(\.id))

        // Board order, so the outcome does not depend on dictionary ordering.
        let saved = positions
            .filter { championIDs.contains($0.key) }
            .sorted { a, b in
                (a.value.row, a.value.col, a.key) < (b.value.row, b.value.col, b.key)
            }
        var kept: [String: HexPosition] = [:]
        var taken: Set<HexPosition> = []
        var displaced: [String] = []
        var used = 0
        for (id, hex) in saved {
            let slots = Self.slots(for: id)
            if used + slots <= Self.maxSize, hex.isOnBoard, !taken.contains(hex) {
                used += slots
                kept[id] = hex
                taken.insert(hex)
            } else {
                displaced.append(id)
            }
        }
        positions = kept
        for id in displaced where slotsUsed + Self.slots(for: id) <= Self.maxSize {
            positions[id] = firstFreeHex()
        }

        var seen: Set<String> = []
        collab = Array(collab.filter { championIDs.contains($0) && seen.insert($0).inserted }
            .prefix(Self.maxCollab))

        emblems = emblems
            .filter { emblemTraitIDs.contains($0.key) && $0.value > 0 }
            .mapValues { min($0, Self.maxEmblems) }

        stars = stars
            .filter { contains($0.key) && $0.value > 1 }
            .mapValues { min($0, Self.maxStars) }
        if let band = sonaBand, !contains(Self.sonaID) || !data.bands.contains(where: { $0.id == band }) {
            sonaBand = nil
        }

        setSize(size)
    }

    private func firstFreeHex() -> HexPosition? {
        let taken = Set(positions.values)
        return HexPosition.all.first { !taken.contains($0) }
    }
}
