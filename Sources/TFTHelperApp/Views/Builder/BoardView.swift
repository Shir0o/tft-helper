import SwiftUI
import TFTHelperCore

/// Optional 4 x 7 positioning board. Click a champion and then a hex, or drag.
struct BoardView: View {
    let store: BuilderStore
    let wide: Bool

    @State private var boardWidth: CGFloat = 0
    @GestureState private var drag: BoardDrag?

    private static let space = "positioningBoard"

    private var geometry: HoneycombGeometry {
        HoneycombGeometry(
            columns: HexPosition.cols,
            count: HexPosition.all.count,
            maxHexWidth: wide ? 82 : 43,
            gap: wide ? 5 : 3
        )
    }

    var body: some View {
        let cells = boardCells
        HoneycombLayout(geometry: geometry) {
            ForEach(cells) { cell in
                hex(cell)
            }
        }
        .coordinateSpace(.named(Self.space))
        .background { widthReader }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("站位棋盤，第 1 排是前排")
    }

    private var boardCells: [BoardCell] {
        var occupants: [HexPosition: TFTChampion] = [:]
        for champion in store.roster {
            if let position = store.team.positions[champion.id] {
                occupants[position] = champion
            }
        }
        return HexPosition.all.map { position in
            let champion = occupants[position]
            return BoardCell(
                position: position,
                champion: champion,
                help: champion.map { store.describe($0) } ?? "空格"
            )
        }
    }

    private func hex(_ cell: BoardCell) -> some View {
        let id = cell.champion?.id
        let isDragged = id != nil && drag?.championID == id
        return BoardHex(
            cell: cell,
            isSelected: id != nil && store.boardSelection == id,
            isTarget: store.boardSelection != nil,
            wide: wide,
            store: store
        )
        .simultaneousGesture(dragGesture(for: id), including: id == nil ? .subviews : .all)
        .offset(isDragged ? (drag?.translation ?? .zero) : .zero)
        .zIndex(zIndex(for: cell, isDragged: isDragged))
    }

    private func zIndex(for cell: BoardCell, isDragged: Bool) -> Double {
        if isDragged { return 20 }
        return cell.champion == nil ? 0 : Double(10 - cell.position.row)
    }

    private func dragGesture(for id: String?) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(Self.space))
            .updating($drag) { value, state, _ in
                if let id {
                    state = BoardDrag(championID: id, translation: value.translation)
                }
            }
            .onEnded { value in
                guard let id else { return }
                let width = geometry.hexWidth(fitting: boardWidth)
                guard let index = geometry.index(at: value.location, hexWidth: width) else { return }
                store.move(id, to: HexPosition.all[index])
            }
    }

    private var widthReader: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { boardWidth = proxy.size.width }
                .onChange(of: proxy.size.width) { _, width in boardWidth = width }
        }
    }
}

private struct BoardDrag: Equatable {
    var championID: String
    var translation: CGSize
}

private struct BoardCell: Identifiable, Equatable {
    var position: HexPosition
    var champion: TFTChampion?
    var help: String

    var id: HexPosition { position }

    var label: String {
        "\(help)，第 \(position.row + 1) 排第 \(position.col + 1) 格"
    }
}

private struct BoardHex: View {
    let cell: BoardCell
    let isSelected: Bool
    let isTarget: Bool
    let wide: Bool
    let store: BuilderStore
    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            store.tapHex(cell.position, occupant: cell.champion?.id)
        } label: {
            content
        }
        .buttonStyle(BareButtonStyle(HexShape()))
        .disabled(cell.champion == nil && !isTarget)
        .accessibilityLabel(cell.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(cell.help)
    }

    @ViewBuilder
    private var content: some View {
        if let champion = cell.champion {
            HexPortrait(champion: champion, edge: isSelected ? palette.selection : nil)
                .overlay(alignment: .bottom) {
                    HexName(text: champion.nameZh, size: wide ? 12 : 11, overhang: wide ? 14 : 4)
                }
        } else {
            HexShape().fill(palette.emptyHex)
        }
    }
}
