import Foundation

public struct TFTChampion: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    /// English name, a second way to match Riot's IDs.
    public let name: String
    /// Official Traditional Chinese (Taiwan) name.
    public let nameZh: String
    public let cost: Int
    /// Trait IDs. Collab is listed only when innate.
    public let traits: [String]
    /// Bundled image resource base name.
    public let image: String
}

public struct TFTTrait: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let nameZh: String
    /// Ascending.
    public let breakpoints: [Int]
    public let hasEmblem: Bool
    /// A band (origin) shared by several champions.
    public let isBand: Bool
    public let image: String

    public var isUnique: Bool { breakpoints == [1] }
}

/// A unit that a trait puts on the board instead of the shop, such as Rock's
/// Infernal Idol. Data Dragon's champion list leaves these out, so they are kept
/// by hand. The instruments' Taiwan names are plain translations, not checked
/// against the game.
public struct TFTSummon: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let nameZh: String
    /// ID of the trait that gives it.
    public let trait: String
}

/// The bundled Set 19 snapshot. Everything is local; nothing is fetched at runtime.
public struct SetData: Codable, Sendable {
    public let setNumber: Int
    public let name: String
    public let patch: String
    public let champions: [TFTChampion]
    public let summons: [TFTSummon]
    public let traits: [TFTTrait]

    /// Loads the bundled `set19.json` resource.
    public static func loadBundled() throws -> SetData {
        guard let url = resourceURL("set19", "json") else {
            throw SetDataError.resourceNotFound
        }
        return try load(from: url)
    }

    public static func load(from url: URL) throws -> SetData {
        try JSONDecoder().decode(SetData.self, from: Data(contentsOf: url))
    }

    /// URL of a bundled `.webp` image, by resource base name.
    public static func imageURL(_ name: String) -> URL? {
        resourceURL(name, "webp")
    }

    public func champion(id: String) -> TFTChampion? {
        champions.first { $0.id == id }
    }

    public func trait(id: String) -> TFTTrait? {
        traits.first { $0.id == id }
    }

    /// Official Taiwan item names by item id.
    static func loadBundledItemNames() throws -> [String: String] {
        guard let url = resourceURL("items-zh-tw", "json") else {
            throw SetDataError.resourceNotFound
        }
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    }

    private static func resourceURL(_ name: String, _ ext: String) -> URL? {
        // The packaged .app keeps the resource bundle in Contents/Resources.
        // When it is there, never fall through to Bundle.module, which traps if missing.
        if let bundleURL = Bundle.main.resourceURL?.appendingPathComponent("tft-helper_TFTHelperCore.bundle"),
           let bundle = Bundle(url: bundleURL) {
            return bundle.url(forResource: name, withExtension: ext)
        }
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
            return url
        }
        return Bundle.module.url(forResource: name, withExtension: ext)
    }
}

public enum SetDataError: Error, LocalizedError {
    case resourceNotFound

    public var errorDescription: String? {
        switch self {
        case .resourceNotFound:
            return "找不到內建的賽季資料（set19.json）。"
        }
    }
}
