import SwiftUI
import TFTHelperCore

extension CompLibrary {
    /// Reads and changes one text of the comp being edited.
    func binding(_ path: WritableKeyPath<Comp, String>, of comp: Comp) -> Binding<String> {
        Binding(
            get: { (self.draft ?? comp)[keyPath: path] },
            set: { text in self.edit { $0[keyPath: path] = text } }
        )
    }
}

// MARK: - Item priority

struct CompPriorityEditor: View {
    let library: CompLibrary
    let comp: Comp
    @Environment(\.palette) private var palette

    var body: some View {
        CompSection(title: "裝備優先順序") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(comp.itemPriority.enumerated()), id: \.element.id) { index, step in
                    row(index, step)
                }
                PickerButton(title: "加入裝備", symbol: "plus", entries: library.catalog?.items ?? []) { item in
                    guard let item else { return }
                    library.edit { $0.itemPriority.append(CompItemStep(itemId: item.id)) }
                }
            }
        }
    }

    private func row(_ index: Int, _ step: CompItemStep) -> some View {
        HStack(spacing: 4) {
            StepNumber(number: index + 1)
            PickerButton(title: library.itemName(step.itemId), entries: library.catalog?.items ?? []) { item in
                guard let item else { return }
                change(step.id) { $0.itemId = item.id }
            }
            championMenu(step)
            Spacer(minLength: 0)
            IconButton(symbol: "chevron.up", label: "往上移") {
                library.edit { $0.moveStep(step.id, by: -1) }
            }
            .disabled(index == 0)
            IconButton(symbol: "chevron.down", label: "往下移") {
                library.edit { $0.moveStep(step.id, by: 1) }
            }
            .disabled(index == comp.itemPriority.count - 1)
            IconButton(symbol: "trash", label: "移除", tint: palette.error) {
                library.edit { $0.itemPriority.removeAll { $0.id == step.id } }
            }
        }
    }

    private func championMenu(_ step: CompItemStep) -> some View {
        Menu {
            Button("不指定英雄") { change(step.id) { $0.championId = nil } }
            Divider()
            ForEach(champions, id: \.self) { id in
                Button(library.championName(id)) { change(step.id) { $0.championId = id } }
            }
        } label: {
            Text(step.championId.map { library.championName($0) } ?? "給誰？").ui(13, .medium)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(FilledButtonStyle(
            fill: palette.control,
            foreground: step.championId == nil ? palette.secondary : palette.text,
            height: 28,
            horizontalPadding: 8
        ))
        .accessibilityLabel("給誰")
        .accessibilityValue(step.championId.map { library.championName($0) } ?? "不指定")
    }

    private var champions: [String] {
        var seen: Set<String> = []
        return comp.units.map(\.championId).filter { seen.insert($0).inserted }
    }

    private func change(_ stepID: UUID, _ change: (inout CompItemStep) -> Void) {
        library.edit { comp in
            guard let index = comp.itemPriority.firstIndex(where: { $0.id == stepID }) else { return }
            change(&comp.itemPriority[index])
        }
    }
}

// MARK: - Champions

struct CompUnitsEditor: View {
    let library: CompLibrary
    let comp: Comp

    var body: some View {
        CompSection(title: "英雄") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(comp.units) { unit in
                    UnitEditor(library: library, unit: unit)
                }
                PickerButton(title: "加入英雄", symbol: "plus", entries: library.catalog?.champions ?? []) { champion in
                    if let champion { library.addUnit(champion.id) }
                }
            }
        }
    }
}

private struct UnitEditor: View {
    let library: CompLibrary
    let unit: CompUnit
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            CompPortrait(library: library, championID: unit.championId)
                .frame(width: 34, height: 39)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    PickerButton(
                        title: library.championName(unit.championId),
                        entries: library.catalog?.champions ?? []
                    ) { champion in
                        guard let champion else { return }
                        library.edit { $0.setChampion(champion.id, of: unit.id) }
                    }
                    Spacer(minLength: 0)
                    stars
                    IconButton(symbol: "trash", label: "移除英雄", tint: palette.error) {
                        library.edit { $0.remove(unit.id) }
                    }
                }
                items
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(library.describe(unit))
    }

    private var stars: some View {
        HStack(spacing: 0) {
            ForEach(1...CompUnit.maxStars, id: \.self) { level in
                let isOn = level <= (unit.stars ?? 0)
                Button {
                    // Clicking the current level clears it.
                    change { $0.stars = $0.stars == level ? nil : level }
                } label: {
                    Image(systemName: isOn ? "star.fill" : "star")
                        .ui(13, .bold)
                        .foregroundStyle(isOn ? palette.gold : palette.secondary)
                        .frame(width: 22, height: 28)
                }
                .buttonStyle(BareButtonStyle(RoundedRectangle(cornerRadius: 6)))
                .accessibilityLabel("\(level) 星")
                .accessibilityAddTraits(level == unit.stars ? .isSelected : [])
                .help("\(level) 星")
            }
        }
    }

    private var items: some View {
        FlowLayout(spacing: 4) {
            ForEach(Array(unit.items.enumerated()), id: \.offset) { index, item in
                PickerButton(
                    title: library.itemName(item),
                    entries: library.catalog?.items ?? [],
                    removeTitle: "移除這件裝備"
                ) { picked in
                    change { unit in
                        guard unit.items.indices.contains(index) else { return }
                        if let picked { unit.items[index] = picked.id } else { unit.items.remove(at: index) }
                    }
                }
            }
            if unit.items.count < CompUnit.maxItems {
                PickerButton(title: "裝備", symbol: "plus", entries: library.catalog?.items ?? []) { picked in
                    guard let picked else { return }
                    change { $0.items.append(picked.id) }
                }
            }
        }
    }

    private func change(_ change: (inout CompUnit) -> Void) {
        library.edit { comp in
            guard let index = comp.units.firstIndex(where: { $0.id == unit.id }) else { return }
            change(&comp.units[index])
        }
    }
}

// MARK: - Notes

struct CompNotesEditor: View {
    let library: CompLibrary
    let comp: Comp
    @Environment(\.palette) private var palette

    var body: some View {
        CompSection(title: "備註") {
            TextEditor(text: library.binding(\.notes, of: comp))
                .ui(13)
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(minHeight: 90)
                .background(palette.control, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel("備註")
        }
    }
}

// MARK: - Controls

private struct IconButton: View {
    let symbol: String
    let label: String
    var tint: Color?
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).ui(12, .bold)
        }
        .buttonStyle(FilledButtonStyle(
            fill: .clear, foreground: tint ?? palette.text, height: 28, horizontalPadding: 4
        ))
        .accessibilityLabel(label)
        .help(label)
    }
}

/// A button that opens a searchable list of champions or items.
private struct PickerButton: View {
    let title: String
    var symbol: String?
    let entries: [CompCatalog.Entry]
    /// Adds a row that picks nothing.
    var removeTitle: String?
    let pick: (CompCatalog.Entry?) -> Void
    @State private var isOpen = false
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            isOpen = true
        } label: {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).ui(11, .bold) }
                Text(title).ui(13, .medium)
            }
        }
        .buttonStyle(FilledButtonStyle(
            fill: palette.control, foreground: palette.text, height: 28, horizontalPadding: 8
        ))
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            EntryPicker(entries: entries, removeTitle: removeTitle) { entry in
                isOpen = false
                pick(entry)
            }
            .environment(\.palette, palette)
        }
    }
}

private struct EntryPicker: View {
    let entries: [CompCatalog.Entry]
    let removeTitle: String?
    let pick: (CompCatalog.Entry?) -> Void
    @State private var query = ""
    @FocusState private var isSearching: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        let matches = CompCatalog.filter(entries, by: query)
        VStack(spacing: 8) {
            TextField("搜尋", text: $query, prompt: Text("搜尋中文或英文名稱").foregroundStyle(palette.secondary))
                .textFieldStyle(.plain)
                .ui(14)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(palette.control, in: RoundedRectangle(cornerRadius: 8))
                .focused($isSearching)
                .onSubmit { if let first = matches.first { pick(first) } }
            if let removeTitle {
                Button {
                    pick(nil)
                } label: {
                    Text(removeTitle).ui(13, .medium)
                }
                .buttonStyle(FilledButtonStyle(
                    fill: .clear, foreground: palette.error, outline: palette.outline, height: 28, expands: true
                ))
            }
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(matches) { entry in
                        Button {
                            pick(entry)
                        } label: {
                            HStack(spacing: 6) {
                                if let cost = entry.cost {
                                    Circle().fill(Palette.cost(cost)).frame(width: 8, height: 8)
                                }
                                Text(entry.nameZh).ui(13, .medium)
                                Text(entry.name)
                                    .ui(12)
                                    .foregroundStyle(palette.secondary)
                                Spacer(minLength: 0)
                            }
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                        }
                        .buttonStyle(BareButtonStyle(RoundedRectangle(cornerRadius: 6)))
                    }
                    if matches.isEmpty {
                        Text("找不到").ui(13).foregroundStyle(palette.secondary).padding(8)
                    }
                }
            }
        }
        .foregroundStyle(palette.text)
        .padding(10)
        .frame(width: 280, height: 320)
        .background(palette.page)
        .onAppear { isSearching = true }
    }
}
