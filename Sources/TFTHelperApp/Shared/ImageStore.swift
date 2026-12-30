import AppKit
import SwiftUI
import TFTHelperCore

/// Loads each bundled portrait or trait icon once. There are about 140 small
/// files, so nothing is ever evicted.
@MainActor
final class ImageStore {
    static let shared = ImageStore()

    private var images: [String: NSImage] = [:]
    private var missing: Set<String> = []

    func image(named name: String) -> NSImage? {
        if let image = images[name] { return image }
        if missing.contains(name) { return nil }
        guard let url = SetData.imageURL(name), let image = NSImage(contentsOf: url) else {
            missing.insert(name)
            return nil
        }
        images[name] = image
        return image
    }
}

/// Champion art that fills whatever frame it gets, with the first character of
/// the name as a fallback. Decorative: the parent carries the label.
struct PortraitImage: View {
    let champion: TFTChampion
    @Environment(\.palette) private var palette

    var body: some View {
        Color.clear
            .overlay { content }
            .clipped()
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        if let image = ImageStore.shared.image(named: champion.image) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
        } else {
            ZStack {
                palette.control
                Text(String(champion.nameZh.prefix(1)))
                    .ui(16, .bold)
                    .foregroundStyle(palette.text)
            }
        }
    }
}

/// Single-colour trait icon.
struct TraitIcon: View {
    let trait: TFTTrait
    let size: CGFloat
    let color: Color

    var body: some View {
        content
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        if let image = ImageStore.shared.image(named: trait.image) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
        } else {
            Text(String(trait.nameZh.prefix(1)))
                .ui(size * 0.6, .bold)
        }
    }
}

/// Pointy-top hexagon that fills its rect.
struct HexShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.25))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.75))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.75))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.25))
            path.closeSubpath()
        }
    }
}

/// Champion art in a hexagon with a cost-coloured edge.
struct HexPortrait: View {
    let champion: TFTChampion
    var edge: Color?

    var body: some View {
        ZStack {
            HexShape().fill(edge ?? Palette.cost(champion.cost))
            PortraitImage(champion: champion)
                .clipShape(HexShape())
                .scaleEffect(0.9)
        }
    }
}
