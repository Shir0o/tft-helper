import SwiftUI
import TFTHelperCore

// MARK: - Alternative items

struct CompAltItemsEditor: View {
    let library: CompLibrary
    let comp: Comp

    var body: some View {
        CompSection(title: "替代裝備") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(comp.altItems) { alternative in
                    EditorRow {
                        ChampionMenu(
                            library: library, champions: comp.championIDs, selection: alternative.championId,
                            none: "不指定英雄", placeholder: "給誰？"
                        ) { champion in
                            library.edit { $0.altItems.update(alternative.id) { $0.championId = champion } }
                        }
                        PickerButton(
                            title: library.itemName(alternative.itemId), itemID: alternative.itemId,
                            entries: library.catalog?.items ?? []
                        ) { item in
                            guard let item else { return }
                            library.edit { $0.altItems.update(alternative.id) { $0.itemId = item.id } }
                        }
                    } note: {
                        NoteField(prompt: "什麼時候拿", text: alternative.when) { text in
                            library.edit { $0.altItems.update(alternative.id) { $0.when = text } }
                        }
                    } remove: {
                        library.edit { $0.altItems.removeAll { $0.id == alternative.id } }
                    }
                }
                PickerButton(title: "加入替代裝備", symbol: "plus", entries: library.catalog?.items ?? []) { item in
                    guard let item else { return }
                    library.edit { $0.altItems.append(CompAltItem(itemId: item.id)) }
                }
            }
        }
    }
}

// MARK: - Early, late and flex

struct CompVariantsEditor: View {
    let library: CompLibrary
    let comp: Comp

    private var champions: [CompCatalog.Entry] { library.catalog?.champions ?? [] }

    var body: some View {
        CompSection(title: "前期陣容") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(comp.earlyUnits) { unit in
                    EditorRow {
                        PickerButton(title: library.championName(unit.championId), entries: champions) { champion in
                            guard let champion else { return }
                            library.edit { $0.earlyUnits.update(unit.id) { $0.championId = champion.id } }
                        }
                        HeldItems(library: library, items: unit.items) { change in
                            library.edit { $0.earlyUnits.update(unit.id) { change(&$0.items) } }
                        }
                    } note: {
                        EmptyView()
                    } remove: {
                        library.edit { $0.earlyUnits.removeAll { $0.id == unit.id } }
                    }
                }
                PickerButton(title: "加入英雄", symbol: "plus", entries: champions) { champion in
                    guard let champion else { return }
                    library.edit { $0.earlyUnits.append(CompUnit(championId: champion.id)) }
                }
            }
        }
        swaps("後期加入", \.lateUnits, replaceable: comp.championIDs, newLevel: 9)
        swaps("彈性替換", \.flexUnits, replaceable: comp.championIDs + comp.lateChampionIDs, newLevel: nil)
    }

    private func swaps(
        _ title: String, _ list: WritableKeyPath<Comp, [CompSwap]>, replaceable: [String], newLevel: Int?
    ) -> some View {
        CompSection(title: title) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(comp[keyPath: list]) { swap in
                    EditorRow {
                        if let level = swap.level {
                            LevelMenu(level: level) { level in
                                library.edit { $0[keyPath: list].update(swap.id) { $0.level = level } }
                            }
                        }
                        PickerButton(title: library.championName(swap.championId), entries: champions) { champion in
                            guard let champion else { return }
                            library.edit { $0[keyPath: list].update(swap.id) { $0.championId = champion.id } }
                        }
                        ChampionMenu(
                            library: library, champions: replaceable, selection: swap.replaces,
                            none: "不指定", placeholder: "換掉誰？", prefix: "換掉"
                        ) { champion in
                            library.edit { $0[keyPath: list].update(swap.id) { $0.replaces = champion } }
                        }
                        HeldItems(library: library, items: swap.items) { change in
                            library.edit { $0[keyPath: list].update(swap.id) { change(&$0.items) } }
                        }
                    } note: {
                        NoteField(prompt: "備註", text: swap.note) { text in
                            library.edit { $0[keyPath: list].update(swap.id) { $0.note = text } }
                        }
                    } remove: {
                        library.edit { $0[keyPath: list].removeAll { $0.id == swap.id } }
                    }
                }
                PickerButton(title: "加入英雄", symbol: "plus", entries: champions) { champion in
                    guard let champion else { return }
                    library.edit { $0[keyPath: list].append(CompSwap(championId: champion.id, level: newLevel)) }
                }
            }
        }
    }
}

private extension Comp {
    /// Each champion on the board once.
    var championIDs: [String] {
        var seen: Set<String> = []
        return units.map(\.championId).filter { seen.insert($0).inserted }
    }

    var lateChampionIDs: [String] {
        let onBoard = Set(championIDs)
        var seen: Set<String> = []
        return lateUnits.map(\.championId).filter { !onBoard.contains($0) && seen.insert($0).inserted }
    }
}

// MARK: - Parts of a row

/// Buttons that wrap, a note under them and a button to remove the row.
private struct EditorRow<Fields: View, Note: View>: View {
    @ViewBuilder let fields: Fields
    @ViewBuilder let note: Note
    let remove: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                FlowLayout(spacing: 4) { fields }
                note
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            IconButton(symbol: "trash", label: "移除", tint: palette.error, action: remove)
        }
    }
}

private struct HeldItems: View {
    let library: CompLibrary
    let items: [String]
    let edit: ((inout [String]) -> Void) -> Void

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
            PickerButton(
                title: library.itemName(item), itemID: item,
                entries: library.catalog?.items ?? [], removeTitle: "移除這件裝備"
            ) { picked in
                edit { items in
                    guard items.indices.contains(index) else { return }
                    if let picked { items[index] = picked.id } else { items.remove(at: index) }
                }
            }
        }
        if items.count < CompUnit.maxItems {
            PickerButton(title: "裝備", symbol: "plus", entries: library.catalog?.items ?? []) { picked in
                guard let picked else { return }
                edit { $0.append(picked.id) }
            }
        }
    }
}

private struct ChampionMenu: View {
    let library: CompLibrary
    let champions: [String]
    let selection: String?
    let none: String
    let placeholder: String
    var prefix = ""
    let pick: (String?) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Menu {
            Button(none) { pick(nil) }
            Divider()
            ForEach(champions, id: \.self) { id in
                Button(library.championName(id)) { pick(id) }
            }
        } label: {
            Text(selection.map { prefix + library.championName($0) } ?? placeholder).ui(13, .medium)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(FilledButtonStyle(
            fill: palette.control,
            foreground: selection == nil ? palette.secondary : palette.text,
            height: 28,
            horizontalPadding: 8
        ))
    }
}

private struct LevelMenu: View {
    let level: Int
    let pick: (Int) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Menu {
            ForEach(CompSwap.levels, id: \.self) { level in
                Button("\(level) 級") { pick(level) }
            }
        } label: {
            Text("\(level) 級").ui(13, .medium)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(FilledButtonStyle(
            fill: palette.control, foreground: palette.text, height: 28, horizontalPadding: 8
        ))
        .accessibilityLabel("等級")
        .accessibilityValue("\(level) 級")
    }
}

private struct NoteField: View {
    let prompt: String
    let text: String
    let change: (String) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        TextField(prompt, text: Binding(get: { text }, set: { change($0) }))
            .textFieldStyle(.plain)
            .ui(13)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(palette.control, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(prompt)
    }
}
