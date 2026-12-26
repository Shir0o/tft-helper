import Foundation

/// Pure geometry for pointy-top hexes in staggered rows: odd rows shift right
/// by half a cell. Shared by the layout and by drag and drop hit testing.
struct HoneycombGeometry: Equatable {
    static let heightRatio: CGFloat = 1.1547

    var columns: Int
    var count: Int
    var maxHexWidth: CGFloat
    var gap: CGFloat
    /// Keeps the height stable when the last row empties.
    var minRows: Int = 1

    var rows: Int {
        max(minRows, (count + columns - 1) / columns)
    }

    /// The largest hex width that fits, never above `maxHexWidth`.
    func hexWidth(fitting available: CGFloat?) -> CGFloat {
        guard let available, available.isFinite else { return maxHexWidth }
        let cells = CGFloat(columns)
        let fitted = (available - gap * (cells - 0.5)) / (cells + 0.5)
        return min(maxHexWidth, max(1, fitted))
    }

    func hexSize(width: CGFloat) -> CGSize {
        CGSize(width: width, height: width * Self.heightRatio)
    }

    func totalSize(hexWidth width: CGFloat) -> CGSize {
        let cells = CGFloat(columns)
        return CGSize(
            width: width * (cells + 0.5) + gap * (cells - 0.5),
            height: width * Self.heightRatio + CGFloat(rows - 1) * rowStep(width)
        )
    }

    func origin(of index: Int, hexWidth width: CGFloat) -> CGPoint {
        let row = index / columns
        let column = index % columns
        let step = width + gap
        let shift = row.isMultiple(of: 2) ? 0 : step / 2
        return CGPoint(x: CGFloat(column) * step + shift, y: CGFloat(row) * rowStep(width))
    }

    /// The cell under `point`, or nil when it is clearly outside the board.
    func index(at point: CGPoint, hexWidth width: CGFloat) -> Int? {
        let size = hexSize(width: width)
        var best: (index: Int, distance: CGFloat)?
        for index in 0..<count {
            let cell = origin(of: index, hexWidth: width)
            let dx = point.x - (cell.x + size.width / 2)
            let dy = point.y - (cell.y + size.height / 2)
            let distance = (dx * dx + dy * dy).squareRoot()
            if best == nil || distance < best!.distance {
                best = (index, distance)
            }
        }
        guard let best, best.distance <= width * 0.75 else { return nil }
        return best.index
    }

    private func rowStep(_ width: CGFloat) -> CGFloat {
        width * Self.heightRatio * 0.75 + gap * 0.866
    }
}
