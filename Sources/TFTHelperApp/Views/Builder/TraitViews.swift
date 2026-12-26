import SwiftUI
import TFTHelperCore

/// Wide layout: one row per trait, scrolling inside the sidebar.
struct TraitSidebar: View {
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        let traits = store.traitCounts
        VStack(alignment: .leading, spacing: 8) {
            Text("羈絆")
                .ui(16, .bold)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 8)
            if traits.isEmpty {
                TraitsEmptyHint().padding(.horizontal, 8)
                Spacer(minLength: 0)
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: 2) {
                        ForEach(traits) { item in
                            TraitRow(item: item, isSelected: store.traitFilter == item.id, store: store)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(.top, 20)
        .padding(.horizontal, 12)
    }
}

/// Narrow layout: wrapping chips under the team.
struct TraitChips: View {
    let store: BuilderStore

    var body: some View {
        let traits = store.traitCounts
        Group {
            if traits.isEmpty {
                TraitsEmptyHint()
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(traits) { item in
                        TraitChip(item: item, isSelected: store.traitFilter == item.id, store: store)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("羈絆")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TraitsEmptyHint: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Text("點下方英雄，羈絆會顯示在這裡。")
            .ui(14)
            .foregroundStyle(palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TraitRow: View {
    let item: TraitCount
    let isSelected: Bool
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            store.toggleTrait(item.id)
        } label: {
            label
        }
        .buttonStyle(BareButtonStyle(RoundedRectangle(cornerRadius: 10)))
        .modifier(TraitDescription(item: item, isSelected: isSelected))
    }

    private var label: some View {
        HStack(spacing: 10) {
            badge
            VStack(alignment: .leading, spacing: 0) {
                Text(item.trait.nameZh)
                    .ui(14, .bold)
                    .foregroundStyle(textColor)
                Text(steps)
                    .ui(12)
                    .foregroundStyle(palette.inactiveText)
                    // K/DA has seven breakpoints.
                    .minimumScaleFactor(0.8)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text("\(item.count)")
                .ui(18, .bold, digits: true)
                .foregroundStyle(textColor)
        }
        .padding(.horizontal, 6)
        .frame(height: 46)
        .background(isSelected ? palette.selectedRow : .clear, in: RoundedRectangle(cornerRadius: 10))
    }

    private var badge: some View {
        HexShape()
            .fill(palette.fill(for: item.tier))
            .frame(width: 34, height: 39)
            .overlay {
                TraitIcon(
                    trait: item.trait,
                    size: 24,
                    color: item.isActive ? .ink : palette.inactiveIcon
                )
            }
    }

    private var textColor: Color {
        item.isActive ? palette.text : palette.inactiveText
    }

    private var steps: String {
        if item.trait.isUnique { return "專屬" }
        let points = item.trait.breakpoints.map(String.init)
        return points.joined(separator: points.count > 4 ? "/" : " / ")
    }
}

private struct TraitChip: View {
    let item: TraitCount
    let isSelected: Bool
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            store.toggleTrait(item.id)
        } label: {
            label
        }
        .buttonStyle(BareButtonStyle(RoundedRectangle(cornerRadius: 8)))
        .modifier(TraitDescription(item: item, isSelected: isSelected))
    }

    private var label: some View {
        HStack(spacing: 5) {
            TraitIcon(trait: item.trait, size: 20, color: item.isActive ? .ink : palette.inactiveIcon)
            Text(text).ui(12, .bold)
        }
        .foregroundStyle(item.isActive ? Color.ink : palette.inactiveText)
        .padding(.leading, 5)
        .padding(.trailing, 9)
        .frame(height: 32)
        .background(palette.fill(for: item.tier), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? palette.selection : .clear, lineWidth: 2)
        }
    }

    private var text: String {
        let name = item.trait.nameZh
        if item.trait.isUnique { return name }
        if item.isActive { return "\(name) \(item.count)" }
        return "\(name) \(item.count)/\(item.trait.breakpoints.first ?? 0)"
    }
}

/// Tooltip and spoken text, the same for rows and chips.
private struct TraitDescription: ViewModifier {
    let item: TraitCount
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(text)
            .accessibilityHint("點一下只看這個羈絆的英雄")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .help("\(text)\n點一下只看這個羈絆的英雄")
    }

    private var text: String {
        var parts = ["\(item.trait.nameZh)（\(item.trait.name)）", "目前 \(item.count)"]
        if item.trait.isUnique {
            parts.append("專屬羈絆")
        } else {
            parts.append("階段 " + item.trait.breakpoints.map(String.init).joined(separator: "、"))
        }
        parts.append(item.isActive ? "已啟動" : "未啟動")
        return parts.joined(separator: "，")
    }
}
