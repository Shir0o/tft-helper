import SwiftUI
import TFTHelperCore

/// Title and team size, the team or the positioning board, the summary line,
/// and in the narrow layout the trait chips.
struct TeamPanel: View {
    let store: BuilderStore
    let wide: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: wide ? 18 : 10) {
            TeamHeader(store: store, wide: wide)
            if store.isPositioning {
                BoardView(store: store, wide: wide)
            } else {
                TeamHoneycomb(store: store, wide: wide)
            }
            TeamSummary(store: store)
            TeamExtras(store: store)
            if !wide {
                TraitChips(store: store)
            }
        }
        .modifier(CardBackground(isCard: !wide, padding: 12))
    }
}

struct CardBackground: ViewModifier {
    let isCard: Bool
    let padding: CGFloat
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        if isCard {
            content
                .padding(padding)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 16))
        } else {
            content
        }
    }
}

private struct TeamHeader: View {
    let store: BuilderStore
    let wide: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            Text("羈絆組陣")
                .ui(wide ? 24 : 18, wide ? .heavy : .bold)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Text("人口")
                .ui(wide ? 14 : 13, .bold)
                .accessibilityHidden(true)
            CountStepper(
                name: "人口",
                display: "\(store.team.slotsUsed)/\(store.team.size)",
                canDecrease: store.canShrink,
                canIncrease: store.canGrow,
                height: wide ? 40 : 36,
                change: { store.resize(by: $0) }
            )
            .help("已用人口／人口上限")
            Button {
                store.clear()
            } label: {
                Text("清空").ui(14, .bold)
            }
            .buttonStyle(FilledButtonStyle(
                fill: palette.control,
                foreground: palette.text,
                height: wide ? 40 : 36
            ))
            .disabled(!store.canClear)
            .help("移除所有英雄和徽章")
        }
    }
}

private struct TeamSummary: View {
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            summary
            Spacer(minLength: 0)
            Button {
                store.togglePositioning()
            } label: {
                Text(store.isPositioning ? "回到隊伍" : "調整站位").ui(14, .medium)
            }
            .buttonStyle(FilledButtonStyle(fill: .clear, foreground: palette.text, outline: palette.outline))
            .help("站位可以不排，不影響羈絆")
        }
    }

    private var summary: some View {
        let count = Text("\(store.team.positions.count)").foregroundStyle(palette.text)
        let gold = Text("\(store.totalCost)").foregroundStyle(palette.gold)
        return HStack(spacing: 4) {
            count.ui(14, .bold)
            Text("位英雄，共").ui(14)
            gold.ui(14, .bold)
            Text("費").ui(14)
        }
        .foregroundStyle(palette.secondary)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Honeycomb row

private struct TeamHoneycomb: View {
    let store: BuilderStore
    let wide: Bool

    var body: some View {
        let roster = store.roster
        let empty = store.emptySlots
        let geometry = HoneycombGeometry(
            columns: 5,
            count: roster.count + empty,
            maxHexWidth: wide ? 104 : 56,
            gap: wide ? 8 : 5,
            minRows: 2
        )
        HoneycombLayout(geometry: geometry) {
            ForEach(Array(roster.enumerated()), id: \.element.id) { index, champion in
                TeamHex(champion: champion, help: store.describe(champion), wide: wide, store: store)
                    // Upper rows on top, so a name is never covered by the next row.
                    .zIndex(Double(10 - index / 5))
            }
            ForEach(0..<empty, id: \.self) { _ in
                EmptyHex()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("隊伍")
    }
}

private struct EmptyHex: View {
    @Environment(\.palette) private var palette

    var body: some View {
        HexShape()
            .fill(palette.emptyHex)
            .accessibilityHidden(true)
    }
}

private struct TeamHex: View {
    let champion: TFTChampion
    let help: String
    let wide: Bool
    let store: BuilderStore

    var body: some View {
        Button {
            store.remove(champion.id)
        } label: {
            HexPortrait(champion: champion)
                .overlay(alignment: .bottom) {
                    HexName(text: champion.nameZh, size: wide ? 14 : 12, overhang: wide ? 14 : 2)
                }
        }
        .buttonStyle(BareButtonStyle(HexShape()))
        .accessibilityLabel("移除\(help)")
        .help("\(help)\n點一下移除")
    }
}

/// Name tag along the bottom of a hex, allowed to stick out a little.
struct HexName: View {
    let text: String
    let size: CGFloat
    let overhang: CGFloat
    @Environment(\.palette) private var palette

    var body: some View {
        Text(text)
            .ui(size, .medium)
            .lineLimit(1)
            .truncationMode(.tail)
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(palette.nameTag, in: RoundedRectangle(cornerRadius: 5))
            .padding(.horizontal, -overhang)
            .allowsHitTesting(false)
    }
}

// MARK: - Special counting rules

/// Controls for the two traits that need more than a list of champions: K/DA
/// counts star levels, and Sona joins a band of the player's choice.
private struct TeamExtras: View {
    let store: BuilderStore

    var body: some View {
        let members = store.starCountedMembers
        if !members.isEmpty {
            StarRow(store: store, members: members)
        }
        if store.hasSona {
            SonaBandRow(store: store)
        }
    }
}

private struct StarRow: View {
    let store: BuilderStore
    let members: [TFTChampion]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("K/DA 星級")
                .ui(13, .bold)
                .accessibilityAddTraits(.isHeader)
                .help("K/DA 計算英雄的總星級，不是人數")
            FlowLayout(spacing: 8) {
                ForEach(members) { champion in
                    StarControl(
                        champion: champion,
                        stars: store.team.starLevel(champion.id),
                        help: store.describe(champion),
                        store: store
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StarControl: View {
    let champion: TFTChampion
    let stars: Int
    let help: String
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            HexPortrait(champion: champion)
                .frame(width: 26, height: 30)
                .padding(.leading, 6)
                .help(help)
            ForEach(1...Team.maxStars, id: \.self) { level in
                starButton(level)
            }
        }
        .background(palette.control, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(help)，目前 \(stars) 星")
    }

    private func starButton(_ level: Int) -> some View {
        Button {
            store.setStars(champion.id, level)
        } label: {
            Image(systemName: level <= stars ? "star.fill" : "star")
                .ui(13, .bold)
                .foregroundStyle(level <= stars ? palette.gold : palette.secondary)
                .frame(width: 28, height: 34)
        }
        .buttonStyle(BareButtonStyle(RoundedRectangle(cornerRadius: 8)))
        .accessibilityLabel("\(champion.nameZh) \(level) 星")
        .accessibilityAddTraits(level == stars ? .isSelected : [])
        .help("\(level) 星")
    }
}

private struct SonaBandRow: View {
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        let bands = store.data?.bands ?? []
        let selected = bands.first { $0.id == store.team.sonaBand }
        HStack(spacing: 8) {
            Text("索娜加入的樂團").ui(13, .bold)
            Spacer(minLength: 0)
            Menu {
                Picker("索娜加入的樂團", selection: bandBinding) {
                    Text("未選擇").tag(String?.none)
                    ForEach(bands) { band in
                        Text(band.nameZh).tag(String?.some(band.id))
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                SelectLabel(title: selected?.nameZh ?? "未選擇")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(FilledButtonStyle(fill: palette.control, foreground: palette.text))
            .frame(width: 150)
            .accessibilityLabel("索娜加入的樂團")
            .accessibilityValue(selected?.nameZh ?? "未選擇")
        }
    }

    private var bandBinding: Binding<String?> {
        Binding(get: { store.team.sonaBand }, set: { store.setSonaBand($0) })
    }
}
