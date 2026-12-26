import Foundation

/// A player's "name#tag".
public struct RiotID: Hashable, Sendable, CustomStringConvertible {
    public let gameName: String
    public let tagLine: String

    public var description: String { "\(gameName)#\(tagLine)" }

    /// Accepts what the client's copy button gives, including invisible
    /// characters and a full-width ＃. Nil if either half is missing.
    public init?(_ text: String) {
        let visible = String(String.UnicodeScalarView(text.unicodeScalars.filter {
            $0.properties.generalCategory != .format && $0.properties.generalCategory != .control
        }))
        let halves = visible.replacingOccurrences(of: "＃", with: "#")
            .split(separator: "#", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard halves.count == 2, halves.allSatisfy({ $0.contains { $0.isLetter || $0.isNumber } }) else { return nil }
        gameName = halves[0]
        tagLine = halves[1]
    }
}

/// The server a player's account plays on.
public enum RiotRegion: String, CaseIterable, Identifiable, Sendable {
    case taiwan = "tw2"
    case southeastAsia = "sg2"
    case vietnam = "vn2"
    case oceania = "oc1"
    case korea = "kr"
    case japan = "jp1"
    case northAmerica = "na1"
    case brazil = "br1"
    case latinAmericaNorth = "la1"
    case latinAmericaSouth = "la2"
    case europeWest = "euw1"
    case europeNordicEast = "eun1"
    case turkey = "tr1"
    case russia = "ru"
    case middleEast = "me1"

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .taiwan: return "台灣"
        case .southeastAsia: return "東南亞"
        case .vietnam: return "越南"
        case .oceania: return "大洋洲"
        case .korea: return "韓國"
        case .japan: return "日本"
        case .northAmerica: return "北美"
        case .brazil: return "巴西"
        case .latinAmericaNorth: return "拉丁美洲北部"
        case .latinAmericaSouth: return "拉丁美洲南部"
        case .europeWest: return "西歐"
        case .europeNordicEast: return "北歐與東歐"
        case .turkey: return "土耳其"
        case .russia: return "俄羅斯"
        case .middleEast: return "中東"
        }
    }

    /// Host prefix that serves this region's TFT matches.
    var matchCluster: String {
        switch self {
        case .taiwan, .southeastAsia, .vietnam, .oceania: return "sea"
        case .korea, .japan: return "asia"
        case .northAmerica, .brazil, .latinAmericaNorth, .latinAmericaSouth: return "americas"
        case .europeWest, .europeNordicEast, .turkey, .russia, .middleEast: return "europe"
        }
    }

    /// Host prefix for looking up a Riot ID. That service has no "sea" host;
    /// any of its three hosts knows every account, so this is just the nearest.
    var accountCluster: String {
        matchCluster == "sea" ? "asia" : matchCluster
    }
}

/// Everything a lookup needs. Printing it never shows the key.
public struct RiotCredentials: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let riotID: RiotID
    public let region: RiotRegion
    let apiKey: String

    /// Nil if the key can't be one, such as when it has spaces in the middle.
    public init?(riotID: RiotID, region: RiotRegion, apiKey: String) {
        guard let key = Self.cleanKey(apiKey) else { return nil }
        self.riotID = riotID
        self.region = region
        self.apiKey = key
    }

    /// The key without surrounding whitespace, or nil if it can't go in a header.
    public static func cleanKey(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let isPlain = key.utf8.allSatisfy { (0x21...0x7E).contains($0) }
        return key.isEmpty || !isPlain ? nil : key
    }

    public var description: String { "RiotCredentials(\(region.rawValue))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [:]) }
}
