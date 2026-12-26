import Foundation

// MARK: - TFT-MATCH-V1 DTOs

public struct RiotMatchDTO: Codable, Sendable {
    public let metadata: RiotMatchMetadata
    public let info: RiotMatchInfo

    public init(metadata: RiotMatchMetadata, info: RiotMatchInfo) {
        self.metadata = metadata
        self.info = info
    }
}

public struct RiotMatchMetadata: Codable, Sendable {
    public let matchId: String?
    public let participants: [String]?

    public init(matchId: String? = nil, participants: [String]? = nil) {
        self.matchId = matchId
        self.participants = participants
    }

    private enum CodingKeys: String, CodingKey {
        case matchId = "match_id"
        case participants
    }
}

public struct RiotMatchInfo: Codable, Sendable {
    public let gameDatetime: Int64?
    public let gameLength: Double?
    public let tftSetNumber: Int?
    public let tftGameType: String?
    public let participants: [RiotMatchParticipant]

    public init(
        gameDatetime: Int64? = nil,
        gameLength: Double? = nil,
        tftSetNumber: Int? = nil,
        tftGameType: String? = nil,
        participants: [RiotMatchParticipant] = []
    ) {
        self.gameDatetime = gameDatetime
        self.gameLength = gameLength
        self.tftSetNumber = tftSetNumber
        self.tftGameType = tftGameType
        self.participants = participants
    }

    private enum CodingKeys: String, CodingKey {
        case gameDatetime = "game_datetime"
        case gameLength = "game_length"
        case tftSetNumber = "tft_set_number"
        case tftGameType = "tft_game_type"
        case participants
    }
}

public struct RiotMatchParticipant: Codable, Sendable {
    public let puuid: String?
    public let placement: Int?
    public let lastRound: Int?
    public let timeEliminated: Double?
    public let level: Int?
    public let traits: [RiotParticipantTrait]?
    public let units: [RiotParticipantUnit]?

    public init(
        puuid: String? = nil,
        placement: Int? = nil,
        lastRound: Int? = nil,
        timeEliminated: Double? = nil,
        level: Int? = nil,
        traits: [RiotParticipantTrait]? = nil,
        units: [RiotParticipantUnit]? = nil
    ) {
        self.puuid = puuid
        self.placement = placement
        self.lastRound = lastRound
        self.timeEliminated = timeEliminated
        self.level = level
        self.traits = traits
        self.units = units
    }

    private enum CodingKeys: String, CodingKey {
        case puuid
        case placement
        case lastRound = "last_round"
        case timeEliminated = "time_eliminated"
        case level
        case traits
        case units
    }
}

public struct RiotParticipantTrait: Codable, Sendable {
    public let name: String
    public let numUnits: Int?
    public let tierCurrent: Int?
    public let tierTotal: Int?

    public init(name: String, numUnits: Int? = nil, tierCurrent: Int? = nil, tierTotal: Int? = nil) {
        self.name = name
        self.numUnits = numUnits
        self.tierCurrent = tierCurrent
        self.tierTotal = tierTotal
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case numUnits = "num_units"
        case tierCurrent = "tier_current"
        case tierTotal = "tier_total"
    }
}

public struct RiotParticipantUnit: Codable, Sendable {
    public let characterId: String
    public let tier: Int?
    public let itemNames: [String]?

    public init(characterId: String, tier: Int? = nil, itemNames: [String]? = nil) {
        self.characterId = characterId
        self.tier = tier
        self.itemNames = itemNames
    }

    private enum CodingKeys: String, CodingKey {
        case characterId = "character_id"
        case tier
        case itemNames
        case itemNamesSnake = "item_names"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.characterId = try container.decode(String.self, forKey: .characterId)
        self.tier = try container.decodeIfPresent(Int.self, forKey: .tier)
        if let camel = try? container.decodeIfPresent([String].self, forKey: .itemNames) {
            self.itemNames = camel
        } else {
            self.itemNames = try container.decodeIfPresent([String].self, forKey: .itemNamesSnake)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(characterId, forKey: .characterId)
        try container.encodeIfPresent(tier, forKey: .tier)
        try container.encodeIfPresent(itemNames, forKey: .itemNames)
    }
}

// MARK: - Client

public enum RiotAPIError: Error, LocalizedError, Sendable {
    case httpStatus(Int, retryAfter: Int?)
    case invalidURL

    public var errorDescription: String? {
        switch self {
        case .httpStatus(let status, let retryAfter):
            if let retryAfter {
                return "Riot API request failed with HTTP status \(status). Retry after \(retryAfter)s."
            }
            return "Riot API request failed with HTTP status \(status)."
        case .invalidURL:
            return "Invalid Riot API URL."
        }
    }
}

public struct RiotMatchClient: Sendable {
    public let apiKey: String
    public let routingRegion: String
    public let transport: any HTTPTransport

    public init(
        apiKey: String,
        routingRegion: String = "americas",
        transport: any HTTPTransport = URLSessionTransport()
    ) {
        self.apiKey = apiKey
        self.routingRegion = routingRegion
        self.transport = transport
    }

    private func request(path: String) async throws -> Data {
        guard let url = URL(string: "https://\(routingRegion).api.riotgames.com\(path)") else {
            throw RiotAPIError.invalidURL
        }
        let response = try await transport.get(
            url,
            headers: [
                "X-Riot-Token": apiKey,
                "Accept": "application/json"
            ]
        )
        guard response.isSuccess else {
            let retryAfter = (response.headers["Retry-After"] ?? response.headers["retry-after"]).flatMap { Int($0) }
            throw RiotAPIError.httpStatus(response.statusCode, retryAfter: retryAfter)
        }
        return response.body
    }

    public func matchIDs(
        puuid: String,
        start: Int = 0,
        count: Int = 20
    ) async throws -> [String] {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        let encoded = puuid.addingPercentEncoding(withAllowedCharacters: allowed) ?? puuid
        let path = "/tft/match/v1/matches/by-puuid/\(encoded)/ids?start=\(start)&count=\(count)"
        let data = try await request(path: path)
        return try JSONDecoder().decode([String].self, from: data)
    }

    public func match(matchId: String) async throws -> RiotMatchDTO {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        let encoded = matchId.addingPercentEncoding(withAllowedCharacters: allowed) ?? matchId
        let data = try await request(path: "/tft/match/v1/matches/\(encoded)")
        return try JSONDecoder().decode(RiotMatchDTO.self, from: data)
    }

    public static func summary(from participant: RiotMatchParticipant) -> RiotMatchSummary {
        let finalBoard = (participant.units ?? []).map { unit in
            RiotFinalUnit(
                characterId: unit.characterId,
                name: nil,
                tier: unit.tier,
                items: unit.itemNames ?? []
            )
        }
        let items = finalBoard.flatMap(\.items)
        let traits = (participant.traits ?? []).map { trait in
            RiotTraitSummary(
                name: trait.name,
                numUnits: trait.numUnits ?? 0,
                tierCurrent: trait.tierCurrent,
                tierTotal: trait.tierTotal
            )
        }
        return RiotMatchSummary(
            finalBoard: finalBoard,
            items: items,
            traits: traits,
            lastRound: participant.lastRound,
            timeEliminated: participant.timeEliminated
        )
    }

    /// Fetches one match and extracts the participant's placement + post-game summary.
    public func summary(
        forMatchID matchId: String,
        puuid: String
    ) async throws -> (placement: Int?, summary: RiotMatchSummary?) {
        let dto = try await match(matchId: matchId)
        let participant = dto.info.participants.first(where: { $0.puuid == puuid })
            ?? dto.info.participants.first
        guard let participant else {
            return (nil, nil)
        }
        let placement = participant.placement.flatMap { (1...8).contains($0) ? $0 : nil }
        return (placement, Self.summary(from: participant))
    }

    /// Post-game sidecar enrichment with final board, items, traits,
    /// `last_round`, and `time_eliminated`. Never fetches augment/legend win rates.
    public func enrich(
        sidecar: Sidecar,
        puuid: String,
        matchId: String? = nil
    ) async throws -> Sidecar {
        let targetMatchId: String
        if let matchId {
            targetMatchId = matchId
        } else {
            let ids = try await matchIDs(puuid: puuid, count: 20)
            guard let first = ids.first else { return sidecar }
            targetMatchId = first
        }

        let dto = try await match(matchId: targetMatchId)
        let participant = dto.info.participants.first(where: { $0.puuid == puuid })
            ?? dto.info.participants.first
        guard let participant else { return sidecar }

        var enriched = sidecar
        if let placement = participant.placement, (1...8).contains(placement) {
            enriched.placement = placement
        }
        enriched.riotMatchSummary = Self.summary(from: participant)
        return enriched
    }
}
