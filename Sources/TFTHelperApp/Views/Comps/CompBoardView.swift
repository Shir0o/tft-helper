import SwiftUI
import TFTHelperCore

/// The 4 by 7 board. While editing, drag a champion, or click it and then a hex.
struct CompBoardView: View {
    let library: CompLibrary
    let comp: Comp
    let isEditing: Bool
    let wide: Bool

    @State private var boardWidth: CGFloat = 0
    @GestureState private var drag: BoardDrag?
    @Environment(\.palette) private var palette

    private static let space = "compBoard"

    private var geometry: HoneycombGeometry {
        HoneycombGeometry(
            columns: HexPosition.cols,
            count: HexPosition.all.count,
            maxHexWidth: wide ? 72 : 52,
            gap: wide ? 5 : 3
        )
    }

    var body: some View {
        VStack(spacing: 10) {
            HoneycombLayout(geometry: geometry) {
                ForEach(HexPosition.all, id: \.self) { position in
                    hex(position)
                }
            }
            .coordinateSpace(.named(Self.space))
            .background { widthReader }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("站位棋盤，第 1 排是前排")
            unplaced
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Hexes

    private func hex(_ position: HexPosition) -> some View {
        let unit = comp.unit(at: position)
        let isDragged = unit != nil && drag?.unitID == unit?.id
        return Group {
            if isEditing {
                Button {
                    library.tapHex(position)
                } label: {
                    face(unit)
                }
                .buttonStyle(BareButtonStyle(HexShape()))
                .disabled(unit == nil && library.movingUnitID == nil)
                .simultaneousGesture(dragGesture(for: unit?.id), including: unit == nil ? .subviews : .all)
            } else {
                face(unit)
            }
        }
        .accessibilityLabel(label(unit, position))
        .help(unit.map { library.describe($0) } ?? "")
        .offset(isDragged ? (drag?.translation ?? .zero) : .zero)
        // Upper rows on top, so a name is never covered by the next row.
        .zIndex(isDragged ? 20 : (unit == nil ? 0 : Double(10 - position.row)))
    }

    @ViewBuilder
    private func face(_ unit: CompUnit?) -> some View {
        if let unit {
            CompPortrait(
                library: library,
                championID: unit.championId,
                edge: library.movingUnitID == unit.id ? palette.selection : nil
            )
            // Both at the bottom: the row above covers the top of a hex.
            .overlay(alignment: .bottom) {
                HexName(
                    text: library.championName(unit.championId),
                    stars: unit.stars ?? 0,
                    size: wide ? 12 : 10,
                    overhang: wide ? 8 : 5
                )
            }
        } else {
            HexShape().fill(palette.emptyHex)
        }
    }

    private func label(_ unit: CompUnit?, _ position: HexPosition) -> String {
        "\(unit.map { library.describe($0) } ?? "空格")，第 \(position.row + 1) 排第 \(position.col + 1) 格"
    }

    // MARK: - Without a position

    @ViewBuilder
    private var unplaced: some View {
        let units = comp.units.filter { $0.position == nil }
        if !units.isEmpty {
            HStack(spacing: 8) {
                Text("沒有站位")
                    .ui(12, .medium)
                    .foregroundStyle(palette.secondary)
                    .fixedSize()
                FlowLayout(spacing: 4) {
                    ForEach(units) { unit in
                        Button {
                            library.pickUp(unit.id)
                        } label: {
                            CompPortrait(
                                library: library,
                                championID: unit.championId,
                                edge: library.movingUnitID == unit.id ? palette.selection : nil
                            )
                            .frame(width: 30, height: 34)
                        }
                        .buttonStyle(BareButtonStyle(HexShape()))
                        .disabled(!isEditing)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(isEditing ? "點英雄，再點棋盤上的格子" : "")
        }
    }

    // MARK: - Dragging

    private func dragGesture(for unitID: UUID?) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(Self.space))
            .updating($drag) { value, state, _ in
                if let unitID {
                    state = BoardDrag(unitID: unitID, translation: value.translation)
                }
            }
            .onEnded { value in
                guard let unitID else { return }
                let width = geometry.hexWidth(fitting: boardWidth)
                let index = geometry.index(at: value.location, hexWidth: width)
                library.drop(unitID, on: index.map { HexPosition.all[$0] })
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
    var unitID: UUID
    var translation: CGSize
}

/// Name tag along the bottom of a hex, allowed to stick out a little, with the
/// star level to aim for on top.
private struct HexName: View {
    let text: String
    let stars: Int
    let size: CGFloat
    let overhang: CGFloat
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: -1) {
            if stars > 1 {
                StarRow(count: stars, size: size - 3)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .background(palette.nameTag, in: RoundedRectangle(cornerRadius: 4))
            }
            Text(text)
                .ui(size, .medium)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(.white)
                .padding(.horizontal, 3)
                .padding(.vertical, 1)
                .background(palette.nameTag, in: RoundedRectangle(cornerRadius: 5))
        }
        .padding(.horizontal, -overhang)
        .allowsHitTesting(false)
    }
}

private struct StarRow: View {
    let count: Int
    let size: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { _ in
                Image(systemName: "star.fill").ui(size, .bold)
            }
        }
        .foregroundStyle(Color(hex: 0xFFC95C))
        .accessibilityHidden(true)
    }
}
