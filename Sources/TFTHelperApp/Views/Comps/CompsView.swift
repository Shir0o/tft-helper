import SwiftUI
import TFTHelperCore

/// The saved comps. Narrow shows the list or one comp; wide shows both.
struct CompsView: View {
    let library: CompLibrary
    let wide: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        @Bindable var library = library
        VStack(spacing: 0) {
            if let problem = library.problem {
                NoticeView(
                    symbol: "exclamationmark.triangle.fill",
                    title: problem,
                    tint: palette.error,
                    dismiss: { library.dismissProblem() }
                )
                .padding([.horizontal, .top], 12)
            }
            content
        }
        .environment(library.icons)
        .sheet(isPresented: $library.isConnectingClaude) {
            ConnectClaudeView()
                .environment(\.palette, palette)
                .environment(\.locale, Formatting.locale)
        }
    }

    @ViewBuilder
    private var content: some View {
        if library.comps.isEmpty, library.draft == nil {
            ScrollView(.vertical) { CompsEmpty(library: library) }
        } else if wide {
            HStack(spacing: 0) {
                CompList(library: library, highlights: shown?.id)
                    .frame(width: 280)
                    // Another comp can't be opened over an unfinished edit.
                    .disabled(library.draft != nil)
                Rectangle().fill(palette.divider).frame(width: 1)
                detail
            }
        } else if library.draft != nil || library.selected != nil {
            detail
        } else {
            CompList(library: library, highlights: nil)
        }
    }

    /// Wide always has a comp to show.
    private var shown: Comp? {
        library.draft ?? library.selected ?? (wide ? library.comps.first : nil)
    }

    @ViewBuilder
    private var detail: some View {
        if let shown {
            CompDetailView(library: library, comp: shown, wide: wide)
                .id(shown.id)
                .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - List

private struct CompList: View {
    let library: CompLibrary
    let highlights: UUID?
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical) {
                LazyVStack(spacing: 8) {
                    ForEach(library.comps) { comp in
                        CompCard(library: library, comp: comp, isHighlighted: comp.id == highlights)
                    }
                }
                .padding(12)
            }
            HStack(spacing: 8) {
                Text("\(library.comps.count) 個陣容")
                    .ui(12, .medium, digits: true)
                    .foregroundStyle(palette.secondary)
                Spacer(minLength: 0)
                Button {
                    library.isConnectingClaude = true
                } label: {
                    Text("用 Claude 新增").ui(13, .medium)
                }
                .buttonStyle(FilledButtonStyle(fill: palette.chip, foreground: palette.text, height: 28))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(palette.sidebar)
            .overlay(alignment: .top) {
                Rectangle().fill(palette.divider).frame(height: 1)
            }
        }
    }
}

private struct CompCard: View {
    let library: CompLibrary
    let comp: Comp
    let isHighlighted: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            library.selectedID = comp.id
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(comp.name)
                        .ui(14, .bold)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !comp.unsure.isEmpty {
                        Image(systemName: "questionmark.circle.fill")
                            .ui(14, .bold)
                            .foregroundStyle(palette.gold)
                            .help("有地方需要確認")
                            .accessibilityLabel("有地方需要確認")
                    }
                }
                FlowLayout(spacing: 4) {
                    ForEach(comp.units) { unit in
                        CompPortrait(library: library, championID: unit.championId)
                            .frame(width: 28, height: 32)
                    }
                }
            }
            .foregroundStyle(palette.text)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isHighlighted ? palette.selectedRow : palette.card,
                in: RoundedRectangle(cornerRadius: 12)
            )
        }
        .buttonStyle(BareButtonStyle(RoundedRectangle(cornerRadius: 12)))
        .accessibilityLabel("\(comp.name)，\(comp.units.count) 位英雄")
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}

private struct CompsEmpty: View {
    let library: CompLibrary
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "hexagon")
                .font(.system(size: 40))
                .foregroundStyle(palette.secondary)
                .accessibilityHidden(true)
            Text("還沒有陣容")
                .ui(18, .bold)
            Text("把陣容截圖貼給 Claude，說「存到 TFT Helper」。英雄、站位、裝備和優先順序都會出現在這裡。")
                .ui(14)
                .foregroundStyle(palette.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                library.isConnectingClaude = true
            } label: {
                Text("連接 Claude").ui(14, .bold)
            }
            .buttonStyle(FilledButtonStyle(fill: palette.accent, foreground: palette.onAccent))
        }
        .foregroundStyle(palette.text)
        .frame(maxWidth: 320)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .padding(.horizontal, 12)
    }
}

// MARK: - Portrait

/// A champion in a hex, the trait's icon for a unit it summons, or the first
/// letter of a unit that isn't in this set.
struct CompPortrait: View {
    let library: CompLibrary
    let championID: String
    var edge: Color?
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            if let champion = library.catalog?.champion(id: championID) {
                HexPortrait(champion: champion, edge: edge)
            } else if let trait = library.catalog?.summoningTrait(of: championID) {
                HexShape()
                    .fill(edge ?? palette.control)
                    .overlay {
                        GeometryReader { proxy in
                            TraitIcon(trait: trait, size: proxy.size.width * 0.55, color: palette.text)
                                .position(x: proxy.size.width / 2, y: proxy.size.height * 0.45)
                        }
                    }
            } else {
                HexShape()
                    .fill(edge ?? palette.control)
                    .overlay {
                        Text(String(library.championName(championID).prefix(1)))
                            .ui(14, .bold)
                            .foregroundStyle(palette.text)
                    }
            }
        }
        .help(library.championName(championID))
        .accessibilityLabel(library.championName(championID))
    }
}
