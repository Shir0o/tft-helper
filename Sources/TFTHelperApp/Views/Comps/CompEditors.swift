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
        OrderedRow(index: index, count: comp.itemPriority.count) {
            PickerButton(
                title: library.itemName(step.itemId), itemID: step.itemId, entries: library.catalog?.items ?? []
            ) { item in
                guard let item else { return }
                change(step.id) { $0.itemId = item.id }
            }
            championMenu(step)
            Spacer(minLength: 0)
        } move: { offset in
            library.edit { $0.itemPriority.move(step.id, by: offset) }
        } remove: {
            library.edit { $0.itemPriority.removeAll { $0.id == step.id } }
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

// MARK: - Component priority

struct CompComponentsEditor: View {
    let library: CompLibrary
    let comp: Comp

    var body: some View {
        // Each component at most once.
        let used = Set(comp.componentPriority.map(\.itemId))
        let unused = (library.catalog?.components ?? []).filter { !used.contains($0.id) }
        CompSection(title: "散件優先順序") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(comp.componentPriority.enumerated()), id: \.element.id) { index, step in
                    OrderedRow(index: index, count: comp.componentPriority.count) {
                        PickerButton(title: library.itemName(step.itemId), itemID: step.itemId, entries: unused) { item in
                            guard let item else { return }
                            library.edit { $0.componentPriority.update(step.id) { $0.itemId = item.id } }
                        }
                        CountMenu(count: step.count) { count in
                            library.edit { $0.componentPriority.update(step.id) { $0.count = count } }
                        }
                        Spacer(minLength: 0)
                    } move: { offset in
                        library.edit { $0.componentPriority.move(step.id, by: offset) }
                    } remove: {
                        library.edit { $0.componentPriority.removeAll { $0.id == step.id } }
                    }
                }
                if !unused.isEmpty {
                    PickerButton(title: "加入散件", symbol: "plus", entries: unused) { item in
                        guard let item else { return }
                        library.edit { $0.componentPriority.append(CompItemStep(itemId: item.id)) }
                    }
                }
            }
        }
    }
}

private struct CountMenu: View {
    let count: Int?
    let pick: (Int?) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Menu {
            Button("不指定") { pick(nil) }
            Divider()
            ForEach(1...9, id: \.self) { count in
                Button("\(count) 個") { pick(count) }
            }
        } label: {
            Text(count.map { "×\($0)" } ?? "幾個？").ui(13, .medium)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(FilledButtonStyle(
            fill: palette.control, foreground: count == nil ? palette.secondary : palette.text,
            height: 28, horizontalPadding: 8
        ))
        .accessibilityLabel("需要幾個")
        .accessibilityValue(count.map { "\($0) 個" } ?? "不指定")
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
                    itemID: item,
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

// MARK: - Augments

struct CompAugmentsEditor: View {
    let library: CompLibrary
    let comp: Comp
    /// The augment just added, to type its name straight away.
    @State private var added: UUID?
    @FocusState private var focused: UUID?
    @Environment(\.palette) private var palette

    var body: some View {
        CompSection(title: "增幅裝置類型優先順序") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(comp.augmentTypes.enumerated()), id: \.element) { index, type in
                    OrderedRow(index: index, count: comp.augmentTypes.count) {
                        Text(type.nameZh).ui(13, .medium)
                        Spacer(minLength: 0)
                    } move: { offset in
                        library.edit { $0.augmentTypes.move(type, by: offset) }
                    } remove: {
                        library.edit { $0.augmentTypes.removeAll { $0 == type } }
                    }
                }
                HStack(spacing: 4) {
                    ForEach(AugmentType.allCases.filter { !comp.augmentTypes.contains($0) }) { type in
                        AddButton(title: type.nameZh) {
                            library.edit { $0.augmentTypes.append(type) }
                        }
                    }
                }
            }
        }
        CompSection(title: "推薦增幅裝置") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(comp.augments.enumerated()), id: \.element.id) { index, augment in
                    OrderedRow(index: index, count: comp.augments.count) {
                        nameField(augment)
                    } move: { offset in
                        library.edit { $0.augments.move(augment.id, by: offset) }
                    } remove: {
                        library.edit { $0.augments.removeAll { $0.id == augment.id } }
                    }
                }
                AddButton(title: "加入增幅裝置") {
                    let augment = CompAugment(name: "")
                    added = augment.id
                    library.edit { $0.augments.append(augment) }
                }
            }
        }
    }

    private func nameField(_ augment: CompAugment) -> some View {
        TextField("增幅裝置名稱", text: Binding(
            get: { augment.name },
            set: { name in
                library.edit { comp in
                    guard let index = comp.augments.firstIndex(where: { $0.id == augment.id }) else { return }
                    comp.augments[index].name = name
                }
            }
        ))
        .textFieldStyle(.plain)
        .ui(13, .medium)
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(palette.control, in: RoundedRectangle(cornerRadius: 8))
        .focused($focused, equals: augment.id)
        .onAppear { if added == augment.id { focused = added } }
        .accessibilityLabel("增幅裝置名稱")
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

/// A numbered row of an ordered list, with buttons to move and remove it.
private struct OrderedRow<Content: View>: View {
    let index: Int
    let count: Int
    @ViewBuilder let content: Content
    let move: (Int) -> Void
    let remove: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 4) {
            StepNumber(number: index + 1)
            content
            IconButton(symbol: "chevron.up", label: "往上移") { move(-1) }
                .disabled(index == 0)
            IconButton(symbol: "chevron.down", label: "往下移") { move(1) }
                .disabled(index == count - 1)
            IconButton(symbol: "trash", label: "移除", tint: palette.error, action: remove)
        }
    }
}

private struct AddButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "plus").ui(11, .bold)
                Text(title).ui(13, .medium)
            }
        }
        .buttonStyle(FilledButtonStyle(
            fill: palette.control, foreground: palette.text, height: 28, horizontalPadding: 8
        ))
    }
}

struct IconButton: View {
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
struct PickerButton: View {
    let title: String
    var symbol: String?
    /// Adds the item's icon.
    var itemID: String?
    let entries: [CompCatalog.Entry]
    /// Adds a row that picks nothing.
    var removeTitle: String?
    let pick: (CompCatalog.Entry?) -> Void
    @State private var isOpen = false
    @Environment(ItemIconLibrary.self) private var icons: ItemIconLibrary?
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            isOpen = true
        } label: {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).ui(11, .bold) }
                if let itemID { ItemIcon(itemID: itemID) }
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
            .environment(icons)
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
                                ItemIcon(itemID: entry.id, size: 20)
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
