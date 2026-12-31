import SwiftUI
import TFTHelperCore

/// The board to open with, who joins late and who can stand in. One card with
/// a line per thing, so the board above stays what the eye goes to.
struct CompVariants: View {
    let library: CompLibrary
    let comp: Comp

    var body: some View {
        if !comp.earlyUnits.isEmpty || !comp.lateUnits.isEmpty || !comp.flexUnits.isEmpty {
            CompSection(title: "前期、後期與替換") {
                if !comp.earlyUnits.isEmpty {
                    CompPart(title: "前期陣容") {
                        CompUnitLines(library: library, lines: comp.earlyUnits.map(CompUnitLine.init))
                    }
                }
                ForEach(levels, id: \.self) { level in
                    CompPart(title: "\(level) 級加入") {
                        CompUnitLines(
                            library: library, lines: comp.lateUnits.filter { $0.level == level }.map(CompUnitLine.init)
                        )
                    }
                }
                if !comp.flexUnits.isEmpty {
                    CompPart(title: "彈性替換") {
                        CompUnitLines(library: library, lines: comp.flexUnits.map(CompUnitLine.init))
                    }
                }
            }
        }
    }

    private var levels: [Int] {
        Set(comp.lateUnits.compactMap(\.level)).sorted()
    }
}

/// A small heading inside a card.
struct CompPart<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).ui(12).foregroundStyle(palette.secondary)
            content
        }
    }
}

// MARK: - Champions in a line

private struct CompUnitLine: Identifiable {
    let id: UUID
    let championID: String
    var stars: Int?
    var replaces: String?
    let items: [String]
    var note = ""

    init(_ unit: CompUnit) {
        id = unit.id
        championID = unit.championId
        stars = unit.stars
        items = unit.items
    }

    init(_ swap: CompSwap) {
        id = swap.id
        championID = swap.championId
        replaces = swap.replaces
        items = swap.items
        note = swap.note
    }

    /// Only a name, so several fit side by side.
    var isPlain: Bool { replaces == nil && items.isEmpty && note.isEmpty }
}

private struct CompUnitLines: View {
    let library: CompLibrary
    let lines: [CompUnitLine]
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(lines.filter { !$0.isPlain }) { line in
                HStack(alignment: .top, spacing: 6) {
                    portrait(line.championID)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            name(line)
                            if let replaced = line.replaces {
                                Text("換掉").ui(12).foregroundStyle(palette.secondary)
                                portrait(replaced)
                                Text(library.championName(replaced)).ui(13)
                            }
                        }
                        .frame(minHeight: 28)
                        .lineLimit(1)
                        if !line.items.isEmpty {
                            FlowLayout(spacing: 4) {
                                ForEach(Array(line.items.enumerated()), id: \.offset) { _, item in
                                    ItemChip(text: library.itemName(item), itemID: item)
                                }
                            }
                        }
                        if !line.note.isEmpty {
                            Text(line.note)
                                .ui(12)
                                .foregroundStyle(palette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            let plain = lines.filter(\.isPlain)
            if !plain.isEmpty {
                FlowLayout(spacing: 10) {
                    ForEach(plain) { line in
                        HStack(spacing: 6) {
                            portrait(line.championID)
                            name(line)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func portrait(_ championID: String) -> some View {
        CompPortrait(library: library, championID: championID)
            .frame(width: 24, height: 28)
            .accessibilityHidden(true)
    }

    private func name(_ line: CompUnitLine) -> some View {
        HStack(spacing: 4) {
            Text(library.championName(line.championID)).ui(13, .medium)
            if let stars = line.stars, stars > 1 { StarLabel(count: stars) }
        }
    }
}

// MARK: - Alternative items

/// The items to use instead, with when to take each.
struct CompAltItems: View {
    let library: CompLibrary
    let items: [CompAltItem]
    @Environment(\.palette) private var palette

    var body: some View {
        let plain = items.filter(\.when.isEmpty)
        VStack(alignment: .leading, spacing: 4) {
            if !plain.isEmpty {
                FlowLayout(spacing: 4) {
                    ForEach(plain) { ItemChip(text: library.itemName($0.itemId), itemID: $0.itemId) }
                }
            }
            ForEach(items.filter { !$0.when.isEmpty }) { item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    ItemChip(text: library.itemName(item.itemId), itemID: item.itemId)
                    Text(item.when)
                        .ui(12)
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
