/// How far a team has progressed in one trait.
public struct TraitCount: Identifiable, Hashable, Sendable {
    public let trait: TFTTrait
    public let count: Int

    public var id: String { trait.id }

    /// Highest breakpoint reached.
    public var activeBreakpoint: Int? { trait.breakpoints.last { $0 <= count } }

    /// Next breakpoint above the count.
    public var nextBreakpoint: Int? { trait.breakpoints.first { $0 > count } }

    public var isActive: Bool { activeBreakpoint != nil }

    public enum Tier: Sendable { case inactive, unique, bronze, silver, gold }

    public var tier: Tier {
        guard let active = activeBreakpoint else { return .inactive }
        if trait.isUnique { return .unique }
        if active == trait.breakpoints.last { return .gold }
        return active == trait.breakpoints.first ? .bronze : .silver
    }
}

public extension SetData {
    /// K/DA adds up its members' star levels instead of counting them.
    static let starCountedTraitID = "DA_KDA19"

    /// The traits Sona can join.
    var bands: [TFTTrait] { traits.filter(\.isBand) }

    /// Champion traits, plus Collab for the team's collaborators, plus emblems.
    /// Sorted: active first, then non-unique before unique, then count, then set order.
    func traitCounts(for team: Team) -> [TraitCount] {
        var counts: [String: Int] = [:]
        for champion in champions where team.contains(champion.id) {
            var ids = Set(champion.traits)
            if team.collab.contains(champion.id) {
                ids.insert(Self.collabTraitID)
            }
            if champion.id == Team.sonaID, let band = team.sonaBand {
                ids.insert(band)
            }
            for id in ids {
                counts[id, default: 0] += id == Self.starCountedTraitID ? team.starLevel(champion.id) : 1
            }
        }
        for (id, n) in team.emblems {
            counts[id, default: 0] += n
        }

        return traits.enumerated()
            .compactMap { order, trait -> (order: Int, value: TraitCount)? in
                guard let count = counts[trait.id], count > 0 else { return nil }
                return (order, TraitCount(trait: trait, count: count))
            }
            .sorted { a, b in
                if a.value.isActive != b.value.isActive { return a.value.isActive }
                if a.value.trait.isUnique != b.value.trait.isUnique { return b.value.trait.isUnique }
                if a.value.count != b.value.count { return a.value.count > b.value.count }
                return a.order < b.order
            }
            .map(\.value)
    }
}
