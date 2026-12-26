import Foundation

/// The user's own part of one TFT match.
public struct OwnMatch: Equatable, Sendable {
    /// From the loading screen until the user was eliminated or won.
    public let played: DateInterval
    public let summary: RiotMatchSummary

    public init(played: DateInterval, summary: RiotMatchSummary) {
        self.played = played
        self.summary = summary
    }

    /// Nil if the response has no usable entry for this player. It never falls
    /// back to someone else's.
    static func decode(_ data: Data, puuid: String) -> OwnMatch? {
        let decoder = JSONDecoder()
        decoder.userInfo[MatchResponse.puuidKey] = puuid
        guard let info = try? decoder.decode(MatchResponse.self, from: data).info,
              let player = info.own,
              let played = info.played(by: player) else { return nil }
        return OwnMatch(played: played, summary: player.summary)
    }
}

// MARK: - Choosing the match

public enum MatchChoice {
    /// The match that covers the most of a game's recordings, or nil if none
    /// does. Clocks and definitions differ a little, so the times needn't
    /// agree, but a slight overlap with the game before or after doesn't count.
    public static func best(for recordings: [DateInterval], among matches: [OwnMatch]) -> OwnMatch? {
        matches
            .filter { isPlausible($0, for: recordings) }
            .max { overlap($0.played, recordings) < overlap($1.played, recordings) }
    }

    /// At least half of the recording or, if that is shorter, of the match.
    static func isPlausible(_ match: OwnMatch, for recordings: [DateInterval]) -> Bool {
        let shared = overlap(match.played, recordings)
        return shared > 0 && shared >= 0.5 * min(match.played.duration, length(of: recordings))
    }

    /// A match that covers over half of the recordings can't be beaten: nobody
    /// plays two at once.
    static func isDecisive(_ match: OwnMatch, for recordings: [DateInterval]) -> Bool {
        overlap(match.played, recordings) > 0.5 * length(of: recordings)
    }

    static func length(of recordings: [DateInterval]) -> TimeInterval {
        recordings.reduce(0) { $0 + $1.duration }
    }

    private static func overlap(_ interval: DateInterval, _ recordings: [DateInterval]) -> TimeInterval {
        recordings.reduce(0) { $0 + (interval.intersection(with: $1)?.duration ?? 0) }
    }
}

public extension Sidecar {
    /// The same for all files of one game.
    var gameKey: String { gameId ?? matchId }

    /// Nil for a recording without any length.
    internal var recordedInterval: DateInterval? {
        let seconds = durationSeconds > 0 ? durationSeconds : endedAt?.timeIntervalSince(startedAt) ?? 0
        return seconds > 0 && seconds.isFinite ? DateInterval(start: startedAt, duration: seconds) : nil
    }

    /// Adds a result. A placement that is already there stays, because the
    /// user may have set it.
    mutating func add(_ match: OwnMatch) {
        riotMatchSummary = match.summary
        if placement == nil { placement = match.summary.placement }
    }
}

// MARK: - Decoding

/// Reads only what the app shows. Other players are skipped by their ID
/// without decoding anything else about them.
private struct MatchResponse: Decodable {
    static let puuidKey = CodingUserInfoKey(rawValue: "puuid")!

    struct Info: Decodable {
        let gameCreation: Double?
        let gameDatetime: Double?
        let gameLength: Double?
        let own: Player?

        private enum CodingKeys: String, CodingKey {
            case gameCreation
            case gameDatetime = "game_datetime"
            case gameLength = "game_length"
            case participants
        }

        private struct PlayerID: Decodable {
            let puuid: String?
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            gameCreation = try? container.decodeIfPresent(Double.self, forKey: .gameCreation)
            gameDatetime = try? container.decodeIfPresent(Double.self, forKey: .gameDatetime)
            gameLength = try? container.decodeIfPresent(Double.self, forKey: .gameLength)

            let wanted = decoder.userInfo[MatchResponse.puuidKey] as? String
            var players = try container.nestedUnkeyedContainer(forKey: .participants)
            var found: Player?
            while !players.isAtEnd, found == nil {
                let entry = try players.superDecoder()
                if let id = try PlayerID(from: entry).puuid, id == wanted {
                    found = try Player(from: entry)
                }
            }
            own = found
        }

        /// Riot documents `game_datetime` only as "Unix timestamp". The start
        /// is therefore taken from `gameCreation`; matches without it are read
        /// as if `game_datetime` were the end, when the result is recorded.
        func played(by player: Player) -> DateInterval? {
            let length = max(gameLength ?? 0, 0)
            let out = player.timeEliminated.flatMap { $0 > 0 ? $0 : nil }
            guard let seconds = out ?? (length > 0 ? length : nil), seconds.isFinite, seconds < 86_400 else { return nil }
            if let gameCreation, gameCreation > 0 {
                return DateInterval(start: Self.date(gameCreation), duration: seconds)
            }
            guard let gameDatetime, gameDatetime > 0, length > 0, length < 86_400 else { return nil }
            return DateInterval(start: Self.date(gameDatetime).addingTimeInterval(-length), duration: seconds)
        }

        /// Milliseconds in practice; seconds are understood too.
        private static func date(_ timestamp: Double) -> Date {
            Date(timeIntervalSince1970: timestamp > 100_000_000_000 ? timestamp / 1000 : timestamp)
        }
    }

    struct Player: Decodable {
        let placement: Int?
        let level: Int?
        let lastRound: Int?
        let timeEliminated: Double?
        let traits: [Trait]?
        let units: [Unit]?

        private enum CodingKeys: String, CodingKey {
            case placement, level, traits, units
            case lastRound = "last_round"
            case timeEliminated = "time_eliminated"
        }

        var summary: RiotMatchSummary {
            let active = (traits ?? []).filter { ($0.tierCurrent ?? 0) > 0 }
            return RiotMatchSummary(
                finalBoard: (units ?? []).map {
                    RiotFinalUnit(characterId: $0.characterID, tier: $0.tier, items: $0.itemNames ?? [])
                },
                traits: active.map {
                    RiotTraitSummary(
                        name: $0.name,
                        numUnits: $0.numUnits ?? 0,
                        tierCurrent: $0.tierCurrent,
                        tierTotal: $0.tierTotal,
                        style: $0.style
                    )
                },
                lastRound: lastRound,
                timeEliminated: timeEliminated,
                placement: placement.flatMap { (1...8).contains($0) ? $0 : nil },
                level: level
            )
        }
    }

    struct Trait: Decodable {
        let name: String
        let numUnits: Int?
        let style: Int?
        let tierCurrent: Int?
        let tierTotal: Int?

        private enum CodingKeys: String, CodingKey {
            case name, style
            case numUnits = "num_units"
            case tierCurrent = "tier_current"
            case tierTotal = "tier_total"
        }
    }

    struct Unit: Decodable {
        let characterID: String
        let tier: Int?
        let itemNames: [String]?

        private enum CodingKeys: String, CodingKey {
            case tier, itemNames
            case characterID = "character_id"
        }
    }

    let info: Info
}
