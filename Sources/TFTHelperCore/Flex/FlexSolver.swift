import Foundation

// MARK: - Public models

public enum FlexPreset: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case collabTraitMax
    case highCostFlex
    case balanced

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .collabTraitMax:
            return "Collab Max"
        case .highCostFlex:
            return "High-Cost Flex"
        case .balanced:
            return "Balanced"
        }
    }
}

public struct MatchPlan: Codable, Equatable, Sendable {
    public var collabUnits: Set<String>
    public var level: Int
    public var heldUnits: Set<String>
    public var emblems: [String: Int]
    public var includeUnlockables: Bool

    public init(
        collabUnits: Set<String> = [],
        level: Int = 8,
        heldUnits: Set<String> = [],
        emblems: [String: Int] = [:],
        includeUnlockables: Bool = false
    ) {
        self.collabUnits = collabUnits
        self.level = level
        self.heldUnits = heldUnits
        self.emblems = emblems
        self.includeUnlockables = includeUnlockables
    }

    public var boardSlots: Int {
        min(max(level, 1), 10)
    }
}

public struct ActiveTrait: Codable, Hashable, Sendable {
    public let name: String
    public let count: Int
    public let activeBreakpoint: Int?
    public let nextBreakpoint: Int?
    public let isActive: Bool

    public init(
        name: String,
        count: Int,
        activeBreakpoint: Int?,
        nextBreakpoint: Int?,
        isActive: Bool
    ) {
        self.name = name
        self.count = count
        self.activeBreakpoint = activeBreakpoint
        self.nextBreakpoint = nextBreakpoint
        self.isActive = isActive
    }

    public var display: String {
        if let activeBreakpoint {
            return "\(name) \(activeBreakpoint) (\(count))"
        }
        if let nextBreakpoint {
            return "\(name) \(count)/\(nextBreakpoint)"
        }
        return "\(name) \(count)"
    }
}

public struct TraitDelta: Codable, Hashable, Sendable {
    public let trait: String
    public let countBefore: Int
    public let countAfter: Int
    public let activeBefore: Int?
    public let activeAfter: Int?

    public init(
        trait: String,
        countBefore: Int,
        countAfter: Int,
        activeBefore: Int?,
        activeAfter: Int?
    ) {
        self.trait = trait
        self.countBefore = countBefore
        self.countAfter = countAfter
        self.activeBefore = activeBefore
        self.activeAfter = activeAfter
    }

    public var traitName: String { trait }
    public var countDelta: Int { countAfter - countBefore }
    public var activatedBreakpoint: Int? {
        guard let activeAfter else { return nil }
        if activeBefore == nil || activeAfter > (activeBefore ?? 0) {
            return activeAfter
        }
        return nil
    }

    public var display: String {
        if let activeAfter, activeAfter != activeBefore, countDelta > 0 {
            return "+\(trait) \(activeAfter)"
        }
        if let activeBefore, activeAfter != activeBefore, countDelta < 0 {
            return "-\(trait) \(activeBefore)"
        }
        let sign = countDelta > 0 ? "+" : ""
        return "\(sign)\(trait) \(countDelta)"
    }
}

public struct UnitSubstitute: Codable, Identifiable, Hashable, Sendable {
    public let champion: TFTChampion
    public let traitDeltas: [TraitDelta]
    public let scoreDelta: Double

    public var id: String { champion.id }
    public var championId: String { champion.id }
    public var championName: String { champion.name }
    public var cost: Int { champion.cost }
    public var deltas: [TraitDelta] { traitDeltas }

    public var summary: String {
        let parts = traitDeltas.map(\.display)
        let deltaText = parts.isEmpty ? "no trait change" : parts.joined(separator: ", ")
        return "\(champion.name) (\(champion.cost)g): \(deltaText)"
    }
}

public struct FlexSlot: Codable, Identifiable, Hashable, Sendable {
    public let index: Int
    public let champion: TFTChampion
    public let bestSubstitutes: [UnitSubstitute]

    public var id: Int { index }
    public var substitutes: [UnitSubstitute] { bestSubstitutes }
}

public struct FlexBoard: Codable, Identifiable, Hashable, Sendable {
    public let rank: Int
    public let champions: [TFTChampion]
    public let activeTraits: [ActiveTrait]
    public let score: Double
    public let slots: [FlexSlot]

    public var id: Int { rank }
    public var units: [TFTChampion] { champions }
    public var activeTraitNames: [String] {
        activeTraits.filter(\.isActive).map(\.name)
    }

    public var substitutesByChampion: [String: [UnitSubstitute]] {
        Dictionary(uniqueKeysWithValues: slots.map { ($0.champion.id, $0.bestSubstitutes) })
    }
}

public struct FlexResult: Codable, Sendable {
    public let preset: FlexPreset
    public let plan: MatchPlan
    public let boards: [FlexBoard]

    public var topBoards: [FlexBoard] { boards }
}

// MARK: - Solver

public struct FlexSolver: Sendable {
    public let setData: SetData

    public init(setData: SetData) {
        self.setData = setData
    }

    public func solve(
        plan: MatchPlan,
        preset: FlexPreset = .balanced,
        maxBoards: Int = 5
    ) -> FlexResult {
        let context = SolverContext(setData: setData, plan: plan, preset: preset)
        let boardStates = context.findTopBoards(maxBoards: max(1, maxBoards))
        let boards = boardStates.enumerated().map { index, state -> FlexBoard in
            context.makeBoard(from: state, rank: index + 1)
        }
        return FlexResult(preset: preset, plan: plan, boards: boards)
    }

    public func solve(
        _ plan: MatchPlan,
        preset: FlexPreset = .balanced,
        maxBoards: Int = 5
    ) -> FlexResult {
        solve(plan: plan, preset: preset, maxBoards: maxBoards)
    }

    public func solve(
        matchPlan: MatchPlan,
        preset: FlexPreset = .balanced,
        maxBoards: Int = 5
    ) -> FlexResult {
        solve(plan: matchPlan, preset: preset, maxBoards: maxBoards)
    }

    public static func solve(
        plan: MatchPlan,
        setData: SetData,
        preset: FlexPreset = .balanced,
        maxBoards: Int = 5
    ) -> FlexResult {
        FlexSolver(setData: setData).solve(plan: plan, preset: preset, maxBoards: maxBoards)
    }
}

// MARK: - Internal solver implementation

private struct ScoreWeights {
    let active: Double
    let collab: Double
    let cost: Double
    let held: Double
    let waste: Double

    static func forPreset(_ preset: FlexPreset) -> ScoreWeights {
        switch preset {
        case .collabTraitMax:
            return ScoreWeights(active: 1.0, collab: 2.1, cost: 0.12, held: 0.7, waste: 1.5)
        case .highCostFlex:
            return ScoreWeights(active: 0.85, collab: 0.6, cost: 1.45, held: 0.85, waste: 1.25)
        case .balanced:
            return ScoreWeights(active: 1.0, collab: 1.0, cost: 0.8, held: 0.85, waste: 1.4)
        }
    }
}

private struct Evaluation {
    let score: Double
    let counts: [String: Int]
}

private struct BeamState {
    let ids: [String]
    let evaluation: Evaluation
}

private struct SolverContext {
    let setData: SetData
    let plan: MatchPlan
    let preset: FlexPreset

    private let championByID: [String: TFTChampion]
    private let traitByName: [String: TFTTrait]
    private let traitByNameLower: [String: String]
    private let eligibleChampions: [TFTChampion]
    private let eligibleByID: [String: TFTChampion]
    private let collabIDs: Set<String>
    private let heldIDs: Set<String>
    private let emblemCounts: [String: Int]
    private let effectiveTraits: [String: [String]]
    private let weights: ScoreWeights
    private let traitOrder: [String]

    init(setData: SetData, plan: MatchPlan, preset: FlexPreset) {
        self.setData = setData
        self.plan = plan
        self.preset = preset
        self.championByID = Dictionary(uniqueKeysWithValues: setData.champions.map { ($0.id, $0) })
        var traits: [String: TFTTrait] = [:]
        var lowerMap: [String: String] = [:]
        for trait in setData.traits {
            traits[trait.name] = trait
            lowerMap[trait.name.lowercased()] = trait.name
            lowerMap[trait.id.lowercased()] = trait.name
        }
        self.traitByName = traits
        self.traitByNameLower = lowerMap

        let canonicalCollab = Set(plan.collabUnits.compactMap { key -> String? in
            guard let champion = setData.champion(id: key) else { return nil }
            return champion.id
        })
        let canonicalHeld = Set(plan.heldUnits.compactMap { key -> String? in
            guard let champion = setData.champion(id: key) else { return nil }
            return champion.id
        })
        self.collabIDs = canonicalCollab
        self.heldIDs = canonicalHeld

        let sona = setData.champions.first(where: { $0.id == "DA_Sona19" || $0.name == "Sona" })
        let autoSona = plan.level >= 10 && !canonicalCollab.isEmpty
        let eligible = setData.champions.filter { champion in
            if !champion.isUnlockable {
                return true
            }
            if plan.includeUnlockables {
                return true
            }
            if autoSona, let sona, champion.id == sona.id {
                return true
            }
            return false
        }
        self.eligibleChampions = eligible
        self.eligibleByID = Dictionary(uniqueKeysWithValues: eligible.map { ($0.id, $0) })

        var emblemMap: [String: Int] = [:]
        for (key, value) in plan.emblems where value > 0 {
            if let trait = setData.trait(namedOrID: key) {
                emblemMap[trait.name, default: 0] += value
            } else if let canonical = lowerMap[key.lowercased()] {
                emblemMap[canonical, default: 0] += value
            }
        }
        self.emblemCounts = emblemMap

        var traitsByChampion: [String: [String]] = [:]
        let eligibleCollabIDs = canonicalCollab.intersection(Set(eligible.map(\.id)))
        for champion in eligible {
            var names: [String] = []
            var seen = Set<String>()
            for rawTrait in champion.traits {
                let canonical = traits[rawTrait]?.name
                    ?? lowerMap[rawTrait.lowercased()]
                    ?? rawTrait
                if seen.insert(canonical).inserted {
                    names.append(canonical)
                }
            }
            if eligibleCollabIDs.contains(champion.id), seen.insert("Collab").inserted {
                names.append("Collab")
            }
            traitsByChampion[champion.id] = names
        }
        self.effectiveTraits = traitsByChampion
        self.weights = ScoreWeights.forPreset(preset)
        self.traitOrder = traits.keys.sorted()
    }

    func findTopBoards(maxBoards: Int) -> [BeamState] {
        let slots = plan.boardSlots
        let seedIDs = buildSeedIDs(slots: slots)
        if seedIDs.count >= slots {
            let evaluation = evaluate(seedIDs)
            return [BeamState(ids: seedIDs, evaluation: evaluation)]
        }

        let beamWidth = 24
        var beam: [BeamState] = [BeamState(ids: seedIDs, evaluation: evaluate(seedIDs))]
        let steps = slots - seedIDs.count

        for _ in 0..<steps {
            var byKey: [String: BeamState] = [:]
            for state in beam {
                let existing = Set(state.ids)
                for champion in eligibleChampions {
                    guard !existing.contains(champion.id) else { continue }
                    let newIDs = (state.ids + [champion.id]).sorted()
                    let key = newIDs.joined(separator: "|")
                    guard byKey[key] == nil else { continue }
                    let eval = evaluate(newIDs)
                    byKey[key] = BeamState(ids: newIDs, evaluation: eval)
                }
            }
            guard !byKey.isEmpty else { break }
            let ordered = byKey.values.sorted(by: isBetter)
            beam = Array(ordered.prefix(beamWidth))
        }

        let unique = beam.sorted(by: isBetter)
        return Array(unique.prefix(maxBoards))
    }

    private func buildSeedIDs(slots: Int) -> [String] {
        var seeds = Set<String>()
        for id in collabIDs where eligibleByID[id] != nil {
            seeds.insert(id)
        }
        for id in heldIDs where eligibleByID[id] != nil {
            seeds.insert(id)
        }
        if plan.level >= 10, !collabIDs.isEmpty {
            if let sona = setData.champions.first(where: { $0.id == "DA_Sona19" || $0.name == "Sona" }),
               eligibleByID[sona.id] != nil {
                seeds.insert(sona.id)
            }
        }

        if seeds.count <= slots {
            return seeds.sorted()
        }

        let ranked = seeds.sorted { lhs, rhs in
            let lEval = evaluate([lhs])
            let rEval = evaluate([rhs])
            if abs(lEval.score - rEval.score) > 1e-9 {
                return lEval.score > rEval.score
            }
            return lhs < rhs
        }
        return Array(ranked.prefix(slots)).sorted()
    }

    private func isBetter(_ lhs: BeamState, _ rhs: BeamState) -> Bool {
        if abs(lhs.evaluation.score - rhs.evaluation.score) > 1e-9 {
            return lhs.evaluation.score > rhs.evaluation.score
        }
        return lhs.ids.joined(separator: "|") < rhs.ids.joined(separator: "|")
    }

    private func canonicalTraitName(_ raw: String) -> String? {
        if let trait = traitByName[raw] {
            return trait.name
        }
        return traitByNameLower[raw.lowercased()]
    }

    private func activeBreakpoint(for traitName: String, count: Int) -> Int? {
        guard let trait = traitByName[traitName] else { return nil }
        return trait.breakpoints.last(where: { $0 <= count })
    }

    private func evaluate(_ ids: [String]) -> Evaluation {
        var counts = emblemCounts
        for id in ids {
            for trait in effectiveTraits[id] ?? [] {
                counts[trait, default: 0] += 1
            }
        }
        return evaluate(counts: counts, ids: ids)
    }

    private func evaluate(counts: [String: Int], ids: [String]) -> Evaluation {
        var activeScore = 0.0
        var collabBonus = 0.0
        var waste = 0.0

        for name in traitOrder {
            let count = counts[name] ?? 0
            guard count > 0 else { continue }
            let trait = traitByName[name]
            let breakpoints = trait?.breakpoints ?? []
            let active = breakpoints.last(where: { $0 <= count })
            if let active {
                let tierIndex = breakpoints.firstIndex(of: active) ?? 0
                activeScore += Double(tierIndex + 1) * 2.0 + Double(active) * 0.25
                if name == "Collab" {
                    if active >= 5 {
                        collabBonus = 18.0
                    } else if active >= 3 {
                        collabBonus = 10.0
                    }
                }
            }
            let wastedPips = max(0, count - (active ?? 0))
            waste += Double(wastedPips)
        }

        var costSum = 0.0
        var heldCount = 0.0
        for id in ids {
            if let champion = championByID[id] {
                costSum += Double(champion.cost)
            }
            if heldIDs.contains(id) {
                heldCount += 1.0
            }
        }

        let score = activeScore * weights.active
            + collabBonus * weights.collab
            + (costSum * 0.5) * weights.cost
            + (heldCount * 1.5) * weights.held
            - waste * weights.waste

        return Evaluation(score: score, counts: counts)
    }

    private func activeTraits(from counts: [String: Int]) -> [ActiveTrait] {
        var activeTraits: [ActiveTrait] = []
        for name in counts.keys.sorted() {
            let count = counts[name] ?? 0
            guard count > 0 else { continue }
            let trait = traitByName[name]
            let breakpoints = trait?.breakpoints ?? []
            let active = breakpoints.last(where: { $0 <= count })
            let next = breakpoints.first(where: { $0 > count })
            activeTraits.append(
                ActiveTrait(
                    name: name,
                    count: count,
                    activeBreakpoint: active,
                    nextBreakpoint: next,
                    isActive: active != nil
                )
            )
        }
        activeTraits.sort { lhs, rhs in
            if lhs.isActive != rhs.isActive {
                return lhs.isActive && !rhs.isActive
            }
            if lhs.count != rhs.count {
                return lhs.count > rhs.count
            }
            return lhs.name < rhs.name
        }
        return activeTraits
    }

    func makeBoard(from state: BeamState, rank: Int) -> FlexBoard {
        let champions = state.ids
            .compactMap { championByID[$0] }
            .sorted { lhs, rhs in
                if lhs.cost != rhs.cost {
                    return lhs.cost > rhs.cost
                }
                if lhs.name != rhs.name {
                    return lhs.name < rhs.name
                }
                return lhs.id < rhs.id
            }

        let finalIDs = champions.map(\.id)
        let finalSet = Set(finalIDs)
        let before = state.evaluation

        let slots = champions.enumerated().map { index, champion -> FlexSlot in
            var rankedSubstitutes: [(substitute: UnitSubstitute, rankScore: Double)] = []
            for candidate in eligibleChampions where !finalSet.contains(candidate.id) {
                var replaced = finalIDs
                replaced[index] = candidate.id
                let after = evaluate(replaced.sorted())
                let deltas = traitDeltas(before: before.counts, after: after.counts)
                let deltaScore = after.score - before.score
                let activationBonus = deltas.reduce(0.0) { partial, delta in
                    let old = delta.activeBefore ?? 0
                    let new = delta.activeAfter ?? 0
                    if new > old {
                        return partial + Double(new - old) * 2.0
                    } else if new < old {
                        return partial - Double(old - new) * 2.0
                    }
                    return partial
                }
                let substitute = UnitSubstitute(
                    champion: candidate,
                    traitDeltas: deltas,
                    scoreDelta: deltaScore
                )
                rankedSubstitutes.append((substitute, deltaScore + activationBonus))
            }
            rankedSubstitutes.sort { lhs, rhs in
                if abs(lhs.rankScore - rhs.rankScore) > 1e-9 {
                    return lhs.rankScore > rhs.rankScore
                }
                return lhs.substitute.champion.id < rhs.substitute.champion.id
            }
            let best = rankedSubstitutes.prefix(5).map { $0.substitute }
            return FlexSlot(index: index, champion: champion, bestSubstitutes: best)
        }

        return FlexBoard(
            rank: rank,
            champions: champions,
            activeTraits: activeTraits(from: before.counts),
            score: before.score,
            slots: slots
        )
    }

    private func traitDeltas(before: [String: Int], after: [String: Int]) -> [TraitDelta] {
        let keys = Set(before.keys).union(after.keys)
        var deltas: [TraitDelta] = []
        for name in keys.sorted() {
            let beforeCount = before[name] ?? 0
            let afterCount = after[name] ?? 0
            let beforeActive = activeBreakpoint(for: name, count: beforeCount)
            let afterActive = activeBreakpoint(for: name, count: afterCount)
            guard beforeCount != afterCount || beforeActive != afterActive else { continue }
            deltas.append(
                TraitDelta(
                    trait: name,
                    countBefore: beforeCount,
                    countAfter: afterCount,
                    activeBefore: beforeActive,
                    activeAfter: afterActive
                )
            )
        }
        return deltas.sorted { lhs, rhs in
            let lhsGain = (lhs.activeAfter ?? 0) > (lhs.activeBefore ?? 0)
            let rhsGain = (rhs.activeAfter ?? 0) > (rhs.activeBefore ?? 0)
            if lhsGain != rhsGain {
                return lhsGain && !rhsGain
            }
            let lhsLoss = (lhs.activeAfter ?? 0) < (lhs.activeBefore ?? 0)
            let rhsLoss = (rhs.activeAfter ?? 0) < (rhs.activeBefore ?? 0)
            if lhsLoss != rhsLoss {
                return !lhsLoss && rhsLoss
            }
            if lhs.countDelta != rhs.countDelta {
                return lhs.countDelta > rhs.countDelta
            }
            return lhs.trait < rhs.trait
        }
    }
}
