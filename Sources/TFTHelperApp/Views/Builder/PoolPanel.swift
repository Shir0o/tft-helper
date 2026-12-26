import SwiftUI
import TFTHelperCore

/// Filters, search, and the grid of champions to pick from.
struct PoolPanel: View {
    let store: BuilderStore
    let wide: Bool
    /// False when an outer page scroll view already contains this panel.
    let scrolls: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if wide {
                    WideFilters(store: store)
                } else {
                    NarrowFilters(store: store)
                }
                hintRow
            }
            .padding(.horizontal, inset)
            if scrolls {
                ScrollView(.vertical) { grid }
            } else {
                grid
            }
        }
        .padding(.top, wide ? 16 : 12)
        .background {
            if !wide {
                RoundedRectangle(cornerRadius: 16).fill(palette.card)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: wide ? 0 : 16))
    }

    private var inset: CGFloat { wide ? 20 : 12 }

    private var grid: some View {
        PoolGrid(store: store, wide: wide)
            .padding(.horizontal, inset)
            .padding(.top, 6)
            .padding(.bottom, 16)
    }

    private var hintRow: some View {
        HStack(spacing: 8) {
            Text(store.hint)
                .ui(13)
                .foregroundStyle(palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            EmblemStepper(store: store)
        }
    }
}

// MARK: - Filters

private struct WideFilters: View {
    let store: BuilderStore

    var body: some View {
        HStack(spacing: 8) {
            Text("英雄")
                .ui(16, .bold)
                .accessibilityAddTraits(.isHeader)
            CostFilters(store: store, wide: true)
            Spacer(minLength: 0)
            SearchField(store: store).frame(minWidth: 100, maxWidth: 180)
            TraitMenu(store: store).frame(width: 140)
        }
    }
}

private struct NarrowFilters: View {
    let store: BuilderStore

    var body: some View {
        VStack(spacing: 8) {
            CostFilters(store: store, wide: false)
            HStack(spacing: 8) {
                TraitMenu(store: store).frame(width: 148)
                SearchField(store: store)
            }
        }
    }
}

private struct CostFilters: View {
    let store: BuilderStore
    let wide: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: wide ? 6 : 4) {
            button(nil)
            ForEach(BuilderStore.costs, id: \.self) { cost in
                button(cost)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("依費用篩選")
    }

    private func button(_ cost: Int?) -> some View {
        let isSelected = store.costFilter == cost
        return Button {
            store.filter(cost: cost)
        } label: {
            Text(cost.map { "\($0) 費" } ?? "全部").ui(wide ? 14 : 13, .bold)
        }
        .buttonStyle(FilledButtonStyle(
            fill: isSelected ? selectedFill(cost) : palette.chip,
            foreground: isSelected ? selectedText(cost) : palette.text,
            horizontalPadding: wide ? 10 : 2,
            expands: !wide
        ))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func selectedFill(_ cost: Int?) -> Color {
        cost.map { Palette.cost($0) } ?? palette.selection
    }

    private func selectedText(_ cost: Int?) -> Color {
        cost == nil ? palette.card : .ink
    }
}

private struct TraitMenu: View {
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        let title = store.selectedTrait?.nameZh ?? "全部羈絆"
        Menu {
            Picker("羈絆", selection: selection) {
                Text("全部羈絆").tag(String?.none)
                ForEach(store.data?.traits ?? []) { trait in
                    Text(trait.nameZh).tag(String?.some(trait.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            SelectLabel(title: title)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(FilledButtonStyle(fill: palette.control, foreground: palette.text, horizontalPadding: 10))
        .accessibilityLabel("依羈絆篩選")
        .accessibilityValue(title)
        .help("只看有這個羈絆的英雄")
    }

    private var selection: Binding<String?> {
        Binding(get: { store.traitFilter }, set: { store.filter(trait: $0) })
    }
}

private struct SearchField: View {
    let store: BuilderStore
    @FocusState private var isFocused: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .ui(13)
                .foregroundStyle(palette.secondary)
                .accessibilityHidden(true)
            TextField("搜尋英雄", text: $store.query, prompt: prompt)
                .textFieldStyle(.plain)
                .ui(14)
                .focused($isFocused)
                .accessibilityLabel("搜尋英雄，可輸入中文或英文名稱")
            if !store.query.isEmpty {
                clearButton
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, store.query.isEmpty ? 10 : 2)
        .frame(height: 36)
        .background(palette.control, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(isFocused ? palette.focus : .clear, lineWidth: 2)
        }
    }

    private var prompt: Text {
        Text("搜尋英雄").foregroundStyle(palette.secondary)
    }

    private var clearButton: some View {
        Button {
            store.query = ""
        } label: {
            Image(systemName: "xmark.circle.fill").ui(13)
        }
        .buttonStyle(FilledButtonStyle(fill: .clear, foreground: palette.secondary, height: 28, horizontalPadding: 6))
        .accessibilityLabel("清除搜尋")
        .help("清除搜尋")
    }
}

/// Shown only while the pool is filtered by a trait that has an emblem.
private struct EmblemStepper: View {
    let store: BuilderStore

    var body: some View {
        if let trait = store.selectedTrait, trait.hasEmblem {
            let count = store.team.emblems[trait.id] ?? 0
            HStack(spacing: 6) {
                Text("徽章")
                    .ui(13, .bold)
                    .accessibilityHidden(true)
                CountStepper(
                    name: "\(trait.nameZh)徽章",
                    display: "\(count)",
                    canDecrease: count > 0,
                    canIncrease: count < Team.maxEmblems,
                    height: 32,
                    change: { store.changeEmblems(by: $0) }
                )
            }
            .fixedSize()
        }
    }
}

// MARK: - Grid

private struct PoolGrid: View {
    let store: BuilderStore
    let wide: Bool

    var body: some View {
        let pool = store.pool
        if pool.isEmpty {
            PoolEmpty(store: store)
        } else {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: wide ? 62 : 56), spacing: 6, alignment: .top)],
                spacing: 12
            ) {
                ForEach(pool) { champion in
                    PoolCell(
                        champion: champion,
                        help: store.describe(champion),
                        isPicked: store.isPicked(champion.id),
                        canPick: store.canPick(champion.id),
                        side: wide ? 54 : 48,
                        store: store
                    )
                }
            }
        }
    }
}

private struct PoolEmpty: View {
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 10) {
            Text(store.team.collab.isEmpty && store.traitFilter == SetData.collabTraitID
                ? "先在「本局合作」選擇英雄"
                : "找不到符合的英雄")
                .ui(14)
                .foregroundStyle(palette.secondary)
            Button {
                store.clearFilters()
            } label: {
                Text("清除篩選").ui(14, .bold)
            }
            .buttonStyle(FilledButtonStyle(fill: palette.control, foreground: palette.text))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }
}

private struct PoolCell: View {
    let champion: TFTChampion
    let help: String
    let isPicked: Bool
    let canPick: Bool
    let side: CGFloat
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            store.pick(champion.id)
        } label: {
            VStack(spacing: 4) {
                portrait
                Text(champion.nameZh)
                    .ui(12)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(palette.text)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(BareButtonStyle(RoundedRectangle(cornerRadius: 10)))
        .disabled(!canPick)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .help(help)
    }

    private var portrait: some View {
        PortraitImage(champion: champion)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Palette.cost(champion.cost), lineWidth: 3)
            }
            // Only the picture fades, so the name stays readable.
            .opacity(canPick ? 1 : 0.45)
            .overlay(alignment: .topTrailing) {
                if isPicked { PickedBadge().offset(x: 5, y: -5) }
            }
    }
}

private struct PickedBadge: View {
    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(Color(hex: 0x0C7A4D), Color.white)
            .ui(19, .bold)
            .accessibilityHidden(true)
    }
}
