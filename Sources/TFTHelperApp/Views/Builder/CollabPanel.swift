import SwiftUI
import TFTHelperCore

/// This game's collaborators. The list is edited by clicking in the pool.
struct CollabPanel: View {
    let store: BuilderStore
    let wide: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: wide ? 12 : 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text("本局合作")
                    .ui(wide ? 16 : 14, .bold)
                    .accessibilityAddTraits(.isHeader)
                if store.isEditingCollab {
                    Text("\(store.team.collab.count)/\(Team.maxCollab)")
                        .ui(12, .medium, digits: true)
                        .foregroundStyle(palette.secondary)
                }
            }
            .fixedSize()
            champions.frame(maxWidth: .infinity)
            editButton
        }
        .modifier(CardBackground(isCard: true, padding: wide ? 14 : 10))
    }

    @ViewBuilder
    private var champions: some View {
        let list = store.collabChampions
        if list.isEmpty {
            Text(store.isEditingCollab ? "點下方英雄選擇" : "尚未選擇")
                .ui(13)
                .foregroundStyle(palette.secondary)
                .frame(minHeight: 39)
        } else {
            HStack(spacing: wide ? 8 : 4) {
                ForEach(list) { champion in
                    CollabPortrait(champion: champion, help: store.describe(champion), wide: wide)
                }
            }
        }
    }

    private var editButton: some View {
        Button {
            store.toggleCollabEditing()
        } label: {
            Text(store.isEditingCollab ? "完成" : "編輯").ui(14, .bold)
        }
        .buttonStyle(FilledButtonStyle(fill: palette.accent, foreground: palette.onAccent, height: wide ? 40 : 36))
        .fixedSize()
        .accessibilityLabel(store.isEditingCollab ? "完成編輯本局合作" : "編輯本局合作")
    }
}

private struct CollabPortrait: View {
    let champion: TFTChampion
    let help: String
    let wide: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 4) {
            HexPortrait(champion: champion)
                .aspectRatio(1 / HoneycombGeometry.heightRatio, contentMode: .fit)
                .frame(maxWidth: wide ? 44 : 34, maxHeight: wide ? 51 : 39)
            if wide {
                Text(champion.nameZh)
                    .ui(12)
                    .lineLimit(1)
                    .foregroundStyle(palette.secondary)
            }
        }
        .frame(maxWidth: wide ? 72 : 34)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(help)
        .help(help)
    }
}
