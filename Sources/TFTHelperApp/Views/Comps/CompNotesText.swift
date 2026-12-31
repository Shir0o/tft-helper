import AppKit
import SwiftUI
import TFTHelperCore

/// A comp's notes, with an icon before every champion and item they name.
/// An item whose icon isn't downloaded yet shows only its name.
struct CompNotesText: View {
    let library: CompLibrary
    let comp: Comp

    var body: some View {
        text
            .ui(13)
            .lineSpacing(3)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(comp.notes)
    }

    private var text: Text {
        guard let finder = library.nameFinder else { return Text(verbatim: comp.notes) }
        return finder.pieces(in: comp.notes, of: comp).reduce(Text(verbatim: "")) { text, piece in
            switch piece {
            case .text(let plain):
                return text + Text(verbatim: plain)
            case .name(let name, let target):
                guard let icon = InlineIcon.image(for: target, in: library) else { return text + Text(verbatim: name) }
                // The word joiner keeps the icon on the same line as its name.
                return text + Text(Image(nsImage: icon)).baselineOffset(-3) + Text(verbatim: "\u{2060}" + name)
            }
        }
    }
}

/// Icons at text size. An image inside a `Text` can't be resized or clipped
/// there, so each is drawn that way once.
@MainActor
private enum InlineIcon {
    private static let side: CGFloat = 16
    /// Between the icon and its name.
    private static let gap: CGFloat = 2
    private static var cache: [CompNameFinder.Target: NSImage] = [:]

    static func image(for target: CompNameFinder.Target, in library: CompLibrary) -> NSImage? {
        if let image = cache[target] { return image }
        let image = draw(target, in: library)
        cache[target] = image
        return image
    }

    private static func draw(_ target: CompNameFinder.Target, in library: CompLibrary) -> NSImage? {
        let square = NSRect(x: 0, y: 0, width: side, height: side)
        switch target {
        case .item(let id):
            return library.icons.image(for: id).map {
                draw($0, clip: NSBezierPath(roundedRect: square, xRadius: side * 0.2, yRadius: side * 0.2), fills: true)
            }
        case .champion(let id):
            if let champion = library.catalog?.champion(id: id) {
                return ImageStore.shared.image(named: champion.image).map { draw($0, clip: hexagon(in: square), fills: true) }
            }
            guard let trait = library.catalog?.summoningTrait(of: id),
                  let art = ImageStore.shared.image(named: trait.image) else { return nil }
            let image = draw(art, clip: NSBezierPath(rect: square), fills: false)
            // One colour, so it takes the colour of the text.
            image.isTemplate = true
            return image
        }
    }

    private static func draw(_ art: NSImage, clip: NSBezierPath, fills: Bool) -> NSImage {
        let side = Self.side
        return NSImage(size: NSSize(width: side + gap, height: side), flipped: false) { _ in
            guard art.size.width > 0, art.size.height > 0 else { return false }
            let scales = (side / art.size.width, side / art.size.height)
            let scale = fills ? max(scales.0, scales.1) : min(scales.0, scales.1)
            let size = NSSize(width: art.size.width * scale, height: art.size.height * scale)
            clip.addClip()
            NSGraphicsContext.current?.imageInterpolation = .high
            art.draw(in: NSRect(
                x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height
            ))
            return true
        }
    }

    /// Pointy-top, like the portraits elsewhere.
    private static func hexagon(in rect: NSRect) -> NSBezierPath {
        let rect = rect.insetBy(dx: rect.width * 0.0625, dy: 0)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.midX, y: rect.minY))
        path.line(to: NSPoint(x: rect.maxX, y: rect.minY + rect.height * 0.25))
        path.line(to: NSPoint(x: rect.maxX, y: rect.minY + rect.height * 0.75))
        path.line(to: NSPoint(x: rect.midX, y: rect.maxY))
        path.line(to: NSPoint(x: rect.minX, y: rect.minY + rect.height * 0.75))
        path.line(to: NSPoint(x: rect.minX, y: rect.minY + rect.height * 0.25))
        path.close()
        return path
    }
}
