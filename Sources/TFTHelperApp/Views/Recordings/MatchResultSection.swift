import SwiftUI
import TFTHelperCore

/// Riot's result for one recording and the button that fetches it. Nothing at
/// all if there is no result and the feature is off.
struct MatchResultSection: View {
    let sidecar: Sidecar
    let results: MatchResults
    @State private var isExpanded = false
    @Environment(\.palette) private var palette

    var body: some View {
        if let summary = sidecar.riotMatchSummary {
            VStack(alignment: .leading, spacing: 8) {
                MatchOverview(summary: summary, isExpanded: $isExpanded)
                if isExpanded {
                    MatchDetails(summary: summary, placement: sidecar.placement)
                }
                if results.isEnabled, isExpanded || status != nil {
                    fetchRow(title: "重新取得戰績")
                }
            }
        } else if results.isEnabled {
            fetchRow(title: "取得戰績")
        }
    }

    private var status: MatchResultsQueue.Status? { results.statuses[sidecar.gameKey] }

    private func fetchRow(title: String) -> some View {
        HStack(spacing: 8) {
            Button {
                results.fetch(sidecar)
            } label: {
                Text(status == .loading ? "查詢中…" : title).ui(13, .medium)
            }
            .buttonStyle(FilledButtonStyle(fill: palette.control, foreground: palette.text, height: 32, horizontalPadding: 9))
            .fixedSize()
            .disabled(results.isBlocked || status == .loading)
            .help(results.isBlocked ? "遊戲或錄影結束後才能查詢" : "向 Riot 查詢這場的名次和最終陣容")
            if let message {
                Text(message)
                    .ui(12)
                    .foregroundStyle(isFailure ? palette.error : palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private var isFailure: Bool {
        // Not finding a match is normal for other game modes.
        if case .failed(let reason) = status { return reason != .noMatch }
        return false
    }

    private var message: String? {
        switch status {
        case nil, .loading: return nil
        case .waiting(nil): return results.isBlocked ? "遊戲結束後會自動查詢。" : "稍後會自動查詢。"
        case .waiting(let reason?): return reason.message + "稍後會自動再試。"
        case .failed(let reason): return reason.message
        }
    }
}

/// Level, last round, traits and portraits. Opens the details.
private struct MatchOverview: View {
    let summary: RiotMatchSummary
    @Binding var isExpanded: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(facts).ui(13, .medium, digits: true)
                    Spacer(minLength: 0)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .ui(11, .bold)
                        .foregroundStyle(palette.secondary)
                }
                if !isExpanded {
                    FlowLayout(spacing: 4) {
                        ForEach(MatchDisplay.traits(summary)) { TraitBadge(item: $0, showsName: false) }
                    }
                    FlowLayout(spacing: 4) {
                        ForEach(MatchDisplay.units(summary)) { UnitPortrait(item: $0) }
                    }
                }
            }
            .foregroundStyle(palette.text)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(BareButtonStyle(RoundedRectangle(cornerRadius: 8)))
        .accessibilityLabel("對戰結果，\(facts)")
        .accessibilityValue(isExpanded ? "已展開" : "已收合")
        .help(isExpanded ? "收合" : "查看最終陣容、裝備和羈絆")
    }

    private var facts: String {
        var parts: [String] = []
        if let level = summary.level { parts.append("等級 \(level)") }
        if let round = summary.lastRound.flatMap(RiotNames.round) { parts.append("最後回合 \(round)") }
        return parts.isEmpty ? "最終陣容" : parts.joined(separator: "，")
    }
}

private struct MatchDetails: View {
    let summary: RiotMatchSummary
    /// As shown on the recording, which the user may have set.
    let placement: Int?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let official = summary.placement, official != placement {
                Text("Riot 記錄的名次：\(Formatting.placement(official))")
                    .ui(13)
                    .foregroundStyle(palette.secondary)
            }
            FlowLayout(spacing: 4) {
                ForEach(MatchDisplay.traits(summary)) { TraitBadge(item: $0, showsName: true) }
            }
            ForEach(MatchDisplay.units(summary)) { item in
                HStack(spacing: 8) {
                    UnitPortrait(item: item)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(item.title).ui(13, .bold)
                        if !item.items.isEmpty {
                            Text(item.items)
                                .ui(12)
                                .foregroundStyle(palette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .foregroundStyle(palette.text)
    }
}

// MARK: - Pieces

private struct UnitPortrait: View {
    let item: MatchDisplay.Unit
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 1) {
            portrait.frame(width: 30, height: 34)
            HStack(spacing: 0) {
                ForEach(0..<item.stars, id: \.self) { _ in
                    Image(systemName: "star.fill").ui(7, .bold)
                }
            }
            .foregroundStyle(palette.gold)
            .frame(height: 8)
        }
        .help(item.items.isEmpty ? item.title : "\(item.title)\n\(item.items)")
    }

    @ViewBuilder
    private var portrait: some View {
        if let champion = item.champion {
            HexPortrait(champion: champion)
        } else {
            HexShape()
                .fill(palette.control)
                .overlay { Text(String(item.name.prefix(1))).ui(14, .bold) }
        }
    }
}

private struct TraitBadge: View {
    let item: MatchDisplay.Trait
    let showsName: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 4) {
            if let trait = item.trait {
                TraitIcon(trait: trait, size: 16, color: .ink)
            }
            Text(showsName || item.trait == nil ? "\(item.name) \(item.count)" : "\(item.count)")
                .ui(12, .bold, digits: true)
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 6)
        .frame(height: 24)
        .background(palette.fill(for: item.tier), in: RoundedRectangle(cornerRadius: 7))
        .help("\(item.name) \(item.count)")
    }
}

// MARK: - Names and order

@MainActor
private enum MatchDisplay {
    struct Unit: Identifiable {
        /// Position on the list: a board can hold the same champion twice.
        let id: Int
        let champion: TFTChampion?
        let name: String
        let stars: Int
        let items: String

        var title: String { stars > 0 ? "\(name) \(stars) 星" : name }
    }

    struct Trait: Identifiable {
        let id: Int
        let trait: TFTTrait?
        let name: String
        let count: Int
        let tier: TraitCount.Tier
    }

    /// Strongest first: by stars, then by cost.
    static func units(_ summary: RiotMatchSummary) -> [Unit] {
        summary.finalBoard.enumerated()
            .map { index, unit in
                let champion = MatchResults.names?.champion(unit.characterId)
                return Unit(
                    id: index,
                    champion: champion,
                    name: champion?.nameZh ?? RiotNames.plainName(unit.characterId),
                    stars: min(max(unit.tier ?? 0, 0), 4),
                    items: unit.items.map { MatchResults.names?.item($0) ?? RiotNames.plainName($0) }.joined(separator: "、")
                )
            }
            .sorted { ($0.stars, $0.champion?.cost ?? 0, $1.id) > ($1.stars, $1.champion?.cost ?? 0, $0.id) }
    }

    static func traits(_ summary: RiotMatchSummary) -> [Trait] {
        summary.traits.enumerated()
            // Files from older versions also list inactive traits.
            .filter { ($0.element.tierCurrent ?? 1) > 0 }
            .sorted {
                ($0.element.style ?? 0, $0.element.numUnits, $1.offset)
                    > ($1.element.style ?? 0, $1.element.numUnits, $0.offset)
            }
            .map { index, summary in
                let trait = MatchResults.names?.trait(summary.name)
                return Trait(
                    id: index,
                    trait: trait,
                    name: trait?.nameZh ?? RiotNames.plainName(summary.name),
                    count: summary.numUnits,
                    tier: tier(summary, trait)
                )
            }
    }

    private static func tier(_ summary: RiotTraitSummary, _ trait: TFTTrait?) -> TraitCount.Tier {
        if trait?.isUnique == true { return .unique }
        switch summary.style ?? 1 {
        case ...1: return .bronze
        case 2: return .silver
        default: return .gold
        }
    }
}
