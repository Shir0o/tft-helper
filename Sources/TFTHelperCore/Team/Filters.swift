public extension SetData {
    /// The team's champions, by cost then set order.
    func sortedTeam(_ team: Team) -> [TFTChampion] {
        byCost(champions.filter { team.contains($0.id) })
    }

    /// Champions matching both filters (nil means any), by cost then set order.
    /// Filtering by Collab also matches the ids in `collab`.
    func champions(cost: Int?, traitID: String?, collab: [String]) -> [TFTChampion] {
        byCost(champions.filter { champion in
            if let cost, champion.cost != cost { return false }
            guard let traitID else { return true }
            return champion.traits.contains(traitID)
                || (traitID == Self.collabTraitID && collab.contains(champion.id))
        })
    }

    private func byCost(_ list: [TFTChampion]) -> [TFTChampion] {
        list.enumerated()
            .sorted { ($0.element.cost, $0.offset) < ($1.element.cost, $1.offset) }
            .map(\.element)
    }
}
