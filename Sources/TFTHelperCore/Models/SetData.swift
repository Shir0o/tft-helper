import Foundation

/// Riot Data Dragon helpers for the bundled Set 19 snapshot.
public enum DataDragon {
    public static let defaultVersion = "16.24.1"

    public static func iconURL(forItemID id: String, version: String = defaultVersion) -> URL {
        URL(string: "https://ddragon.leagueoflegends.com/cdn/\(version)/img/tft-item/\(id).png")!
    }

    public static func iconURL(forChampionID id: String, version: String = defaultVersion) -> URL {
        URL(string: "https://ddragon.leagueoflegends.com/cdn/\(version)/img/tft-champion/\(id).png")!
    }

    public static func iconURL(forTraitID id: String, version: String = defaultVersion) -> URL {
        URL(string: "https://ddragon.leagueoflegends.com/cdn/\(version)/img/tft-trait/\(id).png")!
    }
}

public struct TFTChampion: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let cost: Int
    public let traits: [String]
    public let isUnlockable: Bool
    public let teamPlannerCode: String?

    public init(
        id: String,
        name: String,
        cost: Int,
        traits: [String],
        isUnlockable: Bool = false,
        teamPlannerCode: String? = nil
    ) {
        self.id = id
        self.name = name
        self.cost = cost
        self.traits = traits
        self.isUnlockable = isUnlockable
        self.teamPlannerCode = teamPlannerCode
    }

    public var iconURL: URL {
        DataDragon.iconURL(forChampionID: id)
    }
}

public struct TFTTrait: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let breakpoints: [Int]
    public let description: String
    public let isUnique: Bool

    public init(
        id: String,
        name: String,
        breakpoints: [Int],
        description: String = "",
        isUnique: Bool = false
    ) {
        self.id = id
        self.name = name
        self.breakpoints = breakpoints
        self.description = description
        self.isUnique = isUnique
    }

    public var iconURL: URL {
        DataDragon.iconURL(forTraitID: id)
    }
}

public struct TFTComponent: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let shortName: String
    public let isComponent: Bool

    public init(id: String, name: String, shortName: String, isComponent: Bool = true) {
        self.id = id
        self.name = name
        self.shortName = shortName
        self.isComponent = isComponent
    }

    public var iconURL: URL {
        DataDragon.iconURL(forItemID: id)
    }
}

public struct TFTItem: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let components: [String]
    public let isComponent: Bool

    public init(id: String, name: String, components: [String], isComponent: Bool = false) {
        self.id = id
        self.name = name
        self.components = components
        self.isComponent = isComponent
    }

    public var iconURL: URL {
        DataDragon.iconURL(forItemID: id)
    }
}

public struct SetData: Codable, Sendable {
    public let setNumber: Int
    public let name: String
    public let patch: String
    public let champions: [TFTChampion]
    public let traits: [TFTTrait]
    public let components: [TFTComponent]
    public let items: [TFTItem]

    public init(
        setNumber: Int,
        name: String,
        patch: String,
        champions: [TFTChampion],
        traits: [TFTTrait],
        components: [TFTComponent],
        items: [TFTItem]
    ) {
        self.setNumber = setNumber
        self.name = name
        self.patch = patch
        self.champions = champions
        self.traits = traits
        self.components = components
        self.items = items
    }

    /// Loads the bundled `set19.json` resource.
    public static func loadBundled() throws -> SetData {
        if let resURL = Bundle.main.resourceURL?.appendingPathComponent("tft-helper_TFTHelperCore.bundle"),
           let appBundle = Bundle(url: resURL),
           let url = appBundle.url(forResource: "set19", withExtension: "json") {
            return try load(from: url)
        }
        if let url = Bundle.main.url(forResource: "set19", withExtension: "json") {
            return try load(from: url)
        }
        guard let url = Bundle.module.url(forResource: "set19", withExtension: "json") else {
            throw SetDataError.resourceNotFound
        }
        return try load(from: url)
    }

    public static func load(from url: URL) throws -> SetData {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(SetData.self, from: data)
    }

    public static func iconURL(forItemID id: String, version: String = DataDragon.defaultVersion) -> URL {
        DataDragon.iconURL(forItemID: id, version: version)
    }

    public static func iconURL(forChampionID id: String, version: String = DataDragon.defaultVersion) -> URL {
        DataDragon.iconURL(forChampionID: id, version: version)
    }

    public static func iconURL(forTraitID id: String, version: String = DataDragon.defaultVersion) -> URL {
        DataDragon.iconURL(forTraitID: id, version: version)
    }

    // MARK: - Lookups

    public func champion(id: String) -> TFTChampion? {
        if let exact = champions.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }) {
            return exact
        }
        return champions.first(where: { $0.name.caseInsensitiveCompare(id) == .orderedSame })
    }

    public func champion(named name: String) -> TFTChampion? {
        champion(id: name)
    }

    public func trait(namedOrID key: String) -> TFTTrait? {
        traits.first(where: {
            $0.name.caseInsensitiveCompare(key) == .orderedSame
                || $0.id.caseInsensitiveCompare(key) == .orderedSame
        })
    }

    public func trait(named name: String) -> TFTTrait? {
        trait(namedOrID: name)
    }

    public func item(namedOrID key: String) -> TFTItem? {
        items.first(where: {
            $0.name.caseInsensitiveCompare(key) == .orderedSame
                || $0.id.caseInsensitiveCompare(key) == .orderedSame
        })
    }

    public func item(named name: String) -> TFTItem? {
        item(namedOrID: name)
    }

    public func component(namedOrID key: String) -> TFTComponent? {
        components.first(where: {
            $0.name.caseInsensitiveCompare(key) == .orderedSame
                || $0.shortName.caseInsensitiveCompare(key) == .orderedSame
                || $0.id.caseInsensitiveCompare(key) == .orderedSame
        })
    }

    public func componentName(for id: String) -> String {
        component(namedOrID: id)?.name ?? id
    }

    public func componentShortName(for id: String) -> String {
        component(namedOrID: id)?.shortName ?? id
    }
}

public enum SetDataError: Error, LocalizedError {
    case resourceNotFound

    public var errorDescription: String? {
        switch self {
        case .resourceNotFound:
            return "Bundled set19.json resource was not found."
        }
    }
}
