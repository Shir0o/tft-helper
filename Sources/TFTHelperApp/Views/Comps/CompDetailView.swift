import SwiftUI
import TFTHelperCore

/// One comp: board, items, other champions, augments, notes. The same page
/// edits it, on a copy that 完成 saves.
struct CompDetailView: View {
    let library: CompLibrary
    let comp: Comp
    let wide: Bool
    @State private var isConfirmingDelete = false
    @Environment(\.palette) private var palette

    private var isEditing: Bool { library.draft != nil }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(palette.divider).frame(height: 1)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 12) {
                    if !comp.unsure.isEmpty, !isEditing { unsureNotice }
                    CompBoardView(library: library, comp: comp, isEditing: isEditing, wide: wide)
                        .modifier(CompCardStyle())
                    if isEditing {
                        CompPriorityEditor(library: library, comp: comp)
                        CompComponentsEditor(library: library, comp: comp)
                        CompUnitsEditor(library: library, comp: comp)
                        CompAltItemsEditor(library: library, comp: comp)
                        CompVariantsEditor(library: library, comp: comp)
                        CompAugmentsEditor(library: library, comp: comp)
                        CompNotesEditor(library: library, comp: comp)
                    } else {
                        CompPriority(library: library, comp: comp)
                        CompComponents(library: library, comp: comp)
                        CompItems(library: library, comp: comp)
                        CompVariants(library: library, comp: comp)
                        CompAugments(comp: comp)
                        CompNotes(comp: comp)
                    }
                }
                .padding(wide ? 20 : 12)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
        }
        .onAppear { library.icons.load() }
        .confirmationDialog("刪除「\(comp.name)」？", isPresented: $isConfirmingDelete) {
            Button("刪除", role: .destructive) { library.delete(comp) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("會移到垃圾桶。")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 6) {
            if isEditing {
                nameField
                Button {
                    library.cancelEditing()
                } label: {
                    Text("取消").ui(13, .medium)
                }
                .buttonStyle(FilledButtonStyle(fill: palette.chip, foreground: palette.text, height: 32))
                .keyboardShortcut(.cancelAction)
                Button {
                    library.finishEditing()
                } label: {
                    Text("完成").ui(13, .bold)
                }
                .buttonStyle(FilledButtonStyle(fill: palette.accent, foreground: palette.onAccent, height: 32))
                .disabled(!library.canFinishEditing)
            } else {
                if !wide { backButton }
                Text(comp.name)
                    .ui(16, .bold)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(comp.name)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button {
                    library.startEditing(comp)
                } label: {
                    Text("編輯").ui(13, .medium)
                }
                .buttonStyle(FilledButtonStyle(fill: palette.chip, foreground: palette.text, height: 32))
                Button {
                    isConfirmingDelete = true
                } label: {
                    Image(systemName: "trash").ui(14, .medium)
                }
                .buttonStyle(FilledButtonStyle(
                    fill: .clear, foreground: palette.error, height: 32, horizontalPadding: 7
                ))
                .accessibilityLabel("刪除")
                .help("刪除這個陣容")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var backButton: some View {
        Button {
            library.selectedID = nil
        } label: {
            Image(systemName: "chevron.left").ui(14, .bold)
        }
        .buttonStyle(FilledButtonStyle(fill: .clear, foreground: palette.text, height: 32, horizontalPadding: 7))
        .accessibilityLabel("所有陣容")
        .help("所有陣容")
    }

    private var nameField: some View {
        TextField("陣容名稱", text: library.binding(\.name, of: comp))
            .textFieldStyle(.plain)
            .ui(14, .medium)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(palette.card, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(palette.outline, lineWidth: 1) }
            .accessibilityLabel("陣容名稱")
    }

    private var unsureNotice: some View {
        NoticeView(
            symbol: "questionmark.circle.fill",
            title: "Claude 看不清楚的地方",
            message: comp.unsure.map { "• \($0)" }.joined(separator: "\n"),
            tint: palette.gold,
            actionTitle: "確認無誤",
            action: { library.confirmUnsure(comp) }
        )
    }
}

// MARK: - Sections

struct CompCardStyle: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .padding(12)
            .background(palette.card, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct CompSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .ui(14, .bold)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(CompCardStyle())
    }
}

private struct CompPriority: View {
    let library: CompLibrary
    let comp: Comp
    @Environment(\.palette) private var palette

    var body: some View {
        if !comp.itemPriority.isEmpty {
            CompSection(title: "裝備優先順序") {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(comp.itemPriority.enumerated()), id: \.element.id) { index, step in
                        row(index + 1, step)
                    }
                }
            }
        }
    }

    private func row(_ number: Int, _ step: CompItemStep) -> some View {
        HStack(spacing: 8) {
            StepNumber(number: number)
            ItemIcon(itemID: step.itemId, size: 24)
            Text(library.itemName(step.itemId)).ui(14, .medium)
            if let champion = step.championId {
                Image(systemName: "arrow.right")
                    .ui(11, .bold)
                    .foregroundStyle(palette.secondary)
                    .accessibilityLabel("給")
                CompPortrait(library: library, championID: champion)
                    .frame(width: 24, height: 28)
                    .accessibilityHidden(true)
                Text(library.championName(champion))
                    .ui(13)
                    .foregroundStyle(palette.secondary)
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct CompComponents: View {
    let library: CompLibrary
    let comp: Comp
    @Environment(\.palette) private var palette

    var body: some View {
        if !comp.componentPriority.isEmpty {
            CompSection(title: "散件優先順序") {
                FlowLayout(spacing: 4) {
                    ForEach(Array(comp.componentPriority.enumerated()), id: \.element.id) { index, step in
                        HStack(spacing: 4) {
                            if index > 0 {
                                Image(systemName: "chevron.right")
                                    .ui(11, .bold)
                                    .foregroundStyle(palette.secondary)
                            }
                            ItemChip(text: componentName(step), itemID: step.itemId)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(comp.componentPriority.map(componentName).joined(separator: "、"))
            }
        }
    }

    private func componentName(_ step: CompItemStep) -> String {
        library.itemName(step.itemId) + (step.count.map { " ×\($0)" } ?? "")
    }
}

struct StepNumber: View {
    let number: Int
    @Environment(\.palette) private var palette

    var body: some View {
        Text("\(number)")
            .ui(12, .bold, digits: true)
            .foregroundStyle(Color.ink)
            .frame(width: 22, height: 22)
            .background(palette.tierGold, in: Circle())
    }
}

/// Only champions that hold items or could hold others; the board shows the rest.
private struct CompItems: View {
    let library: CompLibrary
    let comp: Comp

    var body: some View {
        let holders = self.holders
        let unassigned = comp.altItems.filter { $0.championId == nil }
        if !holders.isEmpty || !unassigned.isEmpty {
            CompSection(title: "誰拿什麼裝備") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(holders) { unit in
                        HStack(alignment: .top, spacing: 8) {
                            CompPortrait(library: library, championID: unit.championId)
                                .frame(width: 34, height: 39)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(library.championName(unit.championId)).ui(13, .bold)
                                    if let stars = unit.stars, stars > 1 { StarLabel(count: stars) }
                                }
                                if !unit.items.isEmpty {
                                    FlowLayout(spacing: 4) {
                                        ForEach(Array(unit.items.enumerated()), id: \.offset) { _, item in
                                            ItemChip(text: library.itemName(item), itemID: item)
                                        }
                                    }
                                }
                                let alternatives = self.alternatives(for: unit)
                                if !alternatives.isEmpty {
                                    CompPart(title: "替代") { CompAltItems(library: library, items: alternatives) }
                                }
                            }
                        }
                        .accessibilityElement(children: .contain)
                    }
                    if !unassigned.isEmpty {
                        CompPart(title: "替代裝備") { CompAltItems(library: library, items: unassigned) }
                    }
                }
            }
        }
    }

    private var holders: [CompUnit] {
        comp.units.filter { !$0.items.isEmpty || !alternatives(for: $0).isEmpty }
    }

    /// Shown once, for the first unit who is that champion.
    private func alternatives(for unit: CompUnit) -> [CompAltItem] {
        guard comp.units.first(where: { $0.championId == unit.championId })?.id == unit.id else { return [] }
        return comp.altItems.filter { $0.championId == unit.championId }
    }
}

struct StarLabel: View {
    let count: Int
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { _ in
                Image(systemName: "star.fill").ui(9, .bold)
            }
        }
        .foregroundStyle(palette.gold)
    }
}

struct ItemChip: View {
    let text: String
    /// Adds the item's icon.
    var itemID: String?
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 4) {
            if let itemID { ItemIcon(itemID: itemID) }
            Text(text)
                .ui(12, .medium)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(palette.control, in: RoundedRectangle(cornerRadius: 7))
    }
}

private struct CompAugments: View {
    let comp: Comp
    @Environment(\.palette) private var palette

    var body: some View {
        if !comp.augments.isEmpty || !comp.augmentTypes.isEmpty {
            CompSection(title: "增幅裝置") {
                if !comp.augmentTypes.isEmpty {
                    CompPart(title: "類型優先順序") {
                        HStack(spacing: 6) {
                            ForEach(Array(comp.augmentTypes.enumerated()), id: \.element) { index, type in
                                if index > 0 {
                                    Image(systemName: "chevron.right")
                                        .ui(11, .bold)
                                        .foregroundStyle(palette.secondary)
                                }
                                Text(type.nameZh).ui(14, .medium)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(comp.augmentTypes.map(\.nameZh).joined(separator: "、"))
                    }
                }
                if !comp.augments.isEmpty {
                    CompPart(title: "推薦") {
                        FlowLayout(spacing: 4) {
                            ForEach(comp.augments) { ItemChip(text: $0.name) }
                        }
                    }
                }
            }
        }
    }
}

private struct CompNotes: View {
    let comp: Comp
    @Environment(\.palette) private var palette

    var body: some View {
        if !comp.notes.isEmpty {
            CompSection(title: "備註") {
                Text(comp.notes)
                    .ui(13)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Text(origin)
            .ui(12)
            .foregroundStyle(palette.secondary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
    }

    private var origin: String {
        var parts: [String] = []
        if let source = comp.source { parts.append("來源：\(source)") }
        if let patch = comp.patch { parts.append("版本 \(patch)") }
        let date = comp.updatedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Formatting.locale))
        parts.append("更新於 \(date)")
        return parts.joined(separator: "，")
    }
}
