import SwiftUI
import TFTHelperCore

extension Color {
    nonisolated init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }

    /// Dark text for bright fills: cost colours, tier colours, gold.
    static let ink = Color(hex: 0x0D101A)
}

/// The two approved palettes. Dark comes from the wide mockup and light from
/// the narrow one; both are used in both layouts.
struct Palette: Equatable {
    var page: Color
    var sidebar: Color
    var card: Color
    var control: Color
    var emptyHex: Color
    var chip: Color
    var text: Color
    var secondary: Color
    var gold: Color
    var outline: Color
    var divider: Color
    var selectedRow: Color
    var selection: Color
    var nameTag: Color
    var accent: Color
    var onAccent: Color
    var focus: Color
    var error: Color

    var tierInactive: Color
    var tierUnique: Color
    var tierBronze: Color
    var tierSilver: Color
    var tierGold: Color
    var inactiveText: Color
    var inactiveIcon: Color

    static let record = Color(hex: 0xD32636)

    static func make(dark: Bool, wide: Bool) -> Palette {
        dark ? makeDark(wide: wide) : makeLight(wide: wide)
    }

    private static func makeDark(wide: Bool) -> Palette {
        Palette(
            page: Color(hex: 0x10131F),
            sidebar: Color(hex: 0x171B2B),
            card: Color(hex: 0x1C2136),
            control: Color(hex: 0x2A3049),
            emptyHex: Color(hex: wide ? 0x1E2438 : 0x2A3049),
            chip: Color(hex: wide ? 0x232941 : 0x2A3049),
            text: Color(hex: 0xEEF1FA),
            secondary: Color(hex: 0xC6CDE0),
            gold: Color(hex: 0xFFC95C),
            outline: Color(hex: 0x6F7AA8),
            divider: Color(hex: 0x2A3049),
            selectedRow: Color(hex: 0x323A5C),
            selection: Color(hex: 0xFFFFFF),
            nameTag: Color(hex: 0x0B0E1A),
            accent: Color(hex: 0xF5B437),
            onAccent: Color(hex: 0x1C1503),
            focus: Color(hex: 0x6CB2FF),
            error: Color(hex: 0xFF9C8A),
            tierInactive: Color(hex: 0x2A3049),
            tierUnique: Color(hex: 0xFF7A59),
            tierBronze: Color(hex: 0xC98A55),
            tierSilver: Color(hex: 0xD5DBEB),
            tierGold: Color(hex: 0xF5B437),
            inactiveText: Color(hex: 0xB9C1D8),
            inactiveIcon: Color(hex: 0xFFFFFF)
        )
    }

    private static func makeLight(wide: Bool) -> Palette {
        // Wide puts the builder straight on the page, so the page is white
        // there and the grey moves to the sidebar and the cards.
        Palette(
            page: Color(hex: wide ? 0xFFFFFF : 0xEEF1F6),
            sidebar: Color(hex: 0xF3F5F9),
            card: Color(hex: wide ? 0xF3F5F9 : 0xFFFFFF),
            control: Color(hex: wide ? 0xE3E8F1 : 0xEEF1F6),
            emptyHex: Color(hex: 0xE3E8F1),
            chip: Color(hex: 0xE3E8F1),
            text: Color(hex: 0x161B27),
            secondary: Color(hex: 0x4B5468),
            gold: Color(hex: 0x8A5A00),
            outline: Color(hex: 0x7C8799),
            divider: Color(hex: 0xD6DCE7),
            selectedRow: Color(hex: 0xDCE4F2),
            selection: Color(hex: 0x161B27),
            nameTag: Color(hex: 0x161B27),
            accent: Color(hex: 0x161B27),
            onAccent: Color(hex: 0xFFFFFF),
            focus: Color(hex: 0x1F6FD6),
            error: Color(hex: 0xB3261E),
            tierInactive: Color(hex: wide ? 0xE3E8F1 : 0xF3F5F9),
            tierUnique: Color(hex: 0xFFE0D6),
            tierBronze: Color(hex: 0xCFE0FB),
            tierSilver: Color(hex: 0xCFE0FB),
            tierGold: Color(hex: 0xFFD98A),
            inactiveText: Color(hex: 0x535C70),
            inactiveIcon: Color(hex: 0x161B27)
        )
    }

    func fill(for tier: TraitCount.Tier) -> Color {
        switch tier {
        case .inactive: return tierInactive
        case .unique: return tierUnique
        case .bronze: return tierBronze
        case .silver: return tierSilver
        case .gold: return tierGold
        }
    }

    static func cost(_ cost: Int) -> Color {
        switch cost {
        case 1: return Color(hex: 0x8D99AB)
        case 2: return Color(hex: 0x2FAE72)
        case 3: return Color(hex: 0x3B86F7)
        case 4: return Color(hex: 0xBD55EA)
        case 5: return Color(hex: 0xF5B437)
        default: return Color(hex: 0xFF7A59)
        }
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.make(dark: true, wide: false)
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}
