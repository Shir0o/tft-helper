import AppKit
import SwiftUI

/// System font with PingFang TC first for Chinese, so a Mac set to English or
/// Japanese still draws the Taiwanese glyph shapes.
@MainActor
enum FontBook {
    enum Weight: Hashable {
        case regular, medium, bold, heavy

        var system: NSFont.Weight {
            switch self {
            case .regular: return .regular
            case .medium: return .medium
            case .bold: return .bold
            case .heavy: return .heavy
            }
        }

        var chineseFace: String {
            switch self {
            case .regular: return "PingFangTC-Regular"
            case .medium: return "PingFangTC-Medium"
            case .bold, .heavy: return "PingFangTC-Semibold"
            }
        }
    }

    private struct Key: Hashable {
        var size: CGFloat
        var weight: Weight
        var digits: Bool
    }

    private static var cache: [Key: Font] = [:]

    /// `digits` gives every digit the same width, for clocks and counters.
    static func font(_ size: CGFloat, _ weight: Weight, digits: Bool) -> Font {
        let key = Key(size: size, weight: weight, digits: digits)
        if let cached = cache[key] { return cached }
        let base = digits
            ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight.system)
            : NSFont.systemFont(ofSize: size, weight: weight.system)
        let chinese = NSFontDescriptor(name: weight.chineseFace, size: size)
        let descriptor = base.fontDescriptor.addingAttributes([.cascadeList: [chinese]])
        let resolved = NSFont(descriptor: descriptor, size: size) ?? base
        let font = Font(resolved as CTFont)
        cache[key] = font
        return font
    }
}

extension View {
    @MainActor
    func ui(_ size: CGFloat, _ weight: FontBook.Weight = .regular, digits: Bool = false) -> some View {
        font(FontBook.font(size, weight, digits: digits))
    }
}
