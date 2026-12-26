import Foundation

/// Finds the match that belongs to a game's recordings.
@MainActor
final class RiotMatchLookup {
    /// How far around the recording to ask for matches. Generous, because the
    /// recording may cover only a part of the match.
    static let margin: TimeInterval = 2 * 3600

    private struct AccountResponse: Decodable {
        let puuid: String
    }

    private let client: RiotClient
    /// Riot encrypts player IDs differently for each key, so all of this is
    /// good only for exactly these credentials. Kept in memory only.
    private var knownFor: RiotCredentials?
    private var puuid: String?
    private var matches: [String: OwnMatch] = [:]
    private var unusable: Set<String> = []

    init(client: RiotClient) {
        self.client = client
    }

    func forget() {
        knownFor = nil
        puuid = nil
        matches = [:]
        unusable = []
        client.forgetRateLimit()
    }

    func match(
        for recordings: [DateInterval],
        credentials: RiotCredentials,
        budget: RequestBudget
    ) async throws -> OwnMatch {
        guard let first = recordings.map(\.start).min(), let last = recordings.map(\.end).max() else {
            throw RiotLookupError.noMatch
        }
        if knownFor != credentials {
            forget()
            knownFor = credentials
        }

        let puuid = try await playerID(credentials, budget)
        let ids = try await matchIDs(
            puuid, from: first.addingTimeInterval(-Self.margin), to: last.addingTimeInterval(Self.margin),
            credentials, budget
        )
        var candidates: [OwnMatch] = []
        var sawUnusable = false
        for id in ids {
            do {
                guard let match = try await ownMatch(id, puuid, credentials, budget) else {
                    sawUnusable = true
                    continue
                }
                candidates.append(match)
                if MatchChoice.isDecisive(match, for: recordings) { break }
            } catch RiotClient.Refusal.notFound {
                continue
            } catch RiotClient.Refusal.budgetSpent {
                break
            }
        }
        if let best = MatchChoice.best(for: recordings, among: candidates) { return best }
        throw sawUnusable ? RiotLookupError.unexpectedResponse : RiotLookupError.noMatch
    }

    private func playerID(_ credentials: RiotCredentials, _ budget: RequestBudget) async throws -> String {
        if let puuid { return puuid }
        do {
            let data = try await client.get(.account(credentials.riotID), credentials: credentials, budget: budget)
            guard let account = try? JSONDecoder().decode(AccountResponse.self, from: data), !account.puuid.isEmpty else {
                throw RiotLookupError.unexpectedResponse
            }
            puuid = account.puuid
            return account.puuid
        } catch RiotClient.Refusal.notFound {
            throw RiotLookupError.accountNotFound
        } catch RiotClient.Refusal.badRequest {
            throw RiotLookupError.accountNotFound
        }
    }

    private func matchIDs(
        _ puuid: String, from: Date, to: Date,
        _ credentials: RiotCredentials, _ budget: RequestBudget
    ) async throws -> [String] {
        do {
            let data = try await client.get(
                .matchIDs(puuid: puuid, from: from, to: to), credentials: credentials, budget: budget
            )
            guard let ids = try? JSONDecoder().decode([String].self, from: data) else {
                throw RiotLookupError.unexpectedResponse
            }
            return ids
        } catch RiotClient.Refusal.notFound {
            return []
        } catch RiotClient.Refusal.badRequest {
            // Most likely a player ID this key can't read; ask for a new one next time.
            self.puuid = nil
            throw RiotLookupError.unexpectedResponse
        }
    }

    /// Nil if the match can't be read. A finished match never changes, so each
    /// one is fetched only once.
    private func ownMatch(
        _ id: String, _ puuid: String,
        _ credentials: RiotCredentials, _ budget: RequestBudget
    ) async throws -> OwnMatch? {
        if let match = matches[id] { return match }
        if unusable.contains(id) { return nil }
        let data: Data
        do {
            data = try await client.get(.match(id: id), credentials: credentials, budget: budget)
        } catch RiotClient.Refusal.badRequest {
            unusable.insert(id)
            return nil
        }
        guard let match = OwnMatch.decode(data, puuid: puuid) else {
            unusable.insert(id)
            return nil
        }
        matches[id] = match
        return match
    }
}
