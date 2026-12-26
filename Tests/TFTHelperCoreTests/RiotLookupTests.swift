import Foundation
import XCTest
@testable import TFTHelperCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class RiotAccountTests: XCTestCase {
    func testRiotIDParsing() {
        XCTAssertEqual(RiotID("玩家 一#TW2")?.gameName, "玩家 一")
        XCTAssertEqual(RiotID("  name ＃ 1234 ")?.description, "name#1234")
        // The client's copy button wraps the name in invisible marks.
        XCTAssertEqual(RiotID("\u{2066}name\u{2069}#TW2\n")?.description, "name#TW2")
        for bad in ["", "name", "name#", "#TW2", "a#b#c", "..#..", " # "] {
            XCTAssertNil(RiotID(bad), bad)
        }
    }

    func testKeyMustFitInAHeader() {
        XCTAssertEqual(RiotCredentials.cleanKey("  abc-123\n"), "abc-123")
        for bad in ["", "  ", "a b", "a\nb", "金鑰"] {
            XCTAssertNil(RiotCredentials.cleanKey(bad), bad)
        }
    }

    func testCredentialsNeverPrintTheKey() {
        let credentials = RiotSample.credentials()
        var dumped = ""
        dump(credentials, to: &dumped)
        for text in ["\(credentials)", String(reflecting: credentials), dumped] {
            XCTAssertFalse(text.contains(RiotSample.key), text)
        }
    }
}

final class RiotRequestTests: XCTestCase {
    func testKeyIsOnlyInTheHeader() throws {
        let credentials = RiotSample.credentials()
        let endpoints: [RiotEndpoint] = [
            .account(credentials.riotID),
            .matchIDs(puuid: "p", from: RiotSample.start, to: RiotSample.start),
            .match(id: "TW2_1")
        ]
        for endpoint in endpoints {
            let request = try XCTUnwrap(endpoint.request(for: credentials))
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Riot-Token"), RiotSample.key)
            XCTAssertFalse(try XCTUnwrap(request.url).absoluteString.contains(RiotSample.key))
            XCTAssertEqual(request.url?.scheme, "https")
            XCTAssertNil(request.httpBody)
        }
    }

    func testTaiwanUsesSeaForMatchesAndAsiaForTheAccount() throws {
        let credentials = RiotSample.credentials()
        XCTAssertEqual(
            RiotEndpoint.account(credentials.riotID).request(for: credentials)?.url?.absoluteString,
            "https://asia.api.riotgames.com/riot/account/v1/accounts/by-riot-id/%E7%8E%A9%E5%AE%B6%20%E4%B8%80/TW2"
        )
        XCTAssertEqual(
            RiotEndpoint.match(id: "TW2_1").request(for: credentials)?.url?.absoluteString,
            "https://sea.api.riotgames.com/tft/match/v1/matches/TW2_1"
        )
    }

    func testEveryRegionHasAnAccountHostThatExists() {
        for region in RiotRegion.allCases {
            XCTAssertTrue(["americas", "asia", "europe"].contains(region.accountCluster))
            XCTAssertTrue(["americas", "asia", "europe", "sea"].contains(region.matchCluster))
        }
    }

    func testMatchIDsUseWholeSecondsAndNamesCannotChangeThePath() throws {
        let from = Date(timeIntervalSince1970: 100.7)
        let request = RiotEndpoint.matchIDs(puuid: "a/b?c", from: from, to: from)
            .request(for: RiotSample.credentials())
        XCTAssertEqual(
            request?.url?.absoluteString,
            "https://sea.api.riotgames.com/tft/match/v1/matches/by-puuid/a%2Fb%3Fc/ids?startTime=100&endTime=101&count=20"
        )
    }

    func testMessagesAreShortAndNeverHoldTheKey() {
        let all: [RiotLookupError] = [
            .notConfigured, .missingKey, .keyUnreadable, .invalidKey, .accountNotFound,
            .rateLimited(until: RiotSample.start), .noMatch, .offline, .serverError, .unexpectedResponse, .saveFailed
        ]
        for error in all {
            XCTAssertFalse(error.message.isEmpty)
            XCTAssertLessThan(error.message.count, 50)
            XCTAssertFalse("\(error) \(error.message)".contains(RiotSample.key))
        }
    }
}

final class OwnMatchTests: XCTestCase {
    func testKeepsOnlyTheUsersOwnActiveResult() throws {
        let match = try XCTUnwrap(OwnMatch.decode(RiotSample.match(), puuid: RiotSample.puuid))
        XCTAssertEqual(match.summary.placement, 4)
        XCTAssertEqual(match.summary.level, 8)
        XCTAssertEqual(match.summary.lastRound, 26)
        XCTAssertEqual(match.summary.finalBoard, [
            RiotFinalUnit(characterId: "TFT19_Ahri", tier: 2, items: ["TFT_Item_InfinityEdge"]),
            RiotFinalUnit(characterId: "TFT19_Leona", tier: 1)
        ])
        XCTAssertEqual(match.summary.traits, [
            RiotTraitSummary(name: "TFT19_KDA", numUnits: 3, tierCurrent: 1, tierTotal: 4, style: 1)
        ])
        var sidecar = RiotSample.recording("a")
        sidecar.add(match)
        let saved = String(decoding: try JSONEncoder().encode(sidecar), as: UTF8.self)
        for hidden in ["someone-else", "別人", "Zoe", "Augment", RiotSample.puuid] {
            XCTAssertFalse(saved.contains(hidden), hidden)
        }
    }

    func testNeverFallsBackToAnotherPlayer() {
        XCTAssertNil(OwnMatch.decode(RiotSample.match(puuid: nil), puuid: RiotSample.puuid))
        XCTAssertNil(OwnMatch.decode(Data("[]".utf8), puuid: RiotSample.puuid))
    }

    func testTimesRunFromTheLoadingScreenUntilElimination() throws {
        for creation in [true, false] {
            let data = RiotSample.match(startMinute: 5, minutes: 38, outAfter: 20, creation: creation)
            let played = try XCTUnwrap(OwnMatch.decode(data, puuid: RiotSample.puuid)).played
            XCTAssertEqual(played.start.timeIntervalSince(RiotSample.start), 300, accuracy: 0.01)
            XCTAssertEqual(played.duration, 1200, accuracy: 0.01)
        }
    }

    func testPlacementSetByHandStays() throws {
        let match = try XCTUnwrap(OwnMatch.decode(RiotSample.match(placement: 4), puuid: RiotSample.puuid))
        var byHand = RiotSample.recording("a", placement: 2)
        byHand.add(match)
        XCTAssertEqual(byHand.placement, 2)
        XCTAssertEqual(byHand.riotMatchSummary?.placement, 4)
        var unset = RiotSample.recording("a")
        unset.add(match)
        XCTAssertEqual(unset.placement, 4)
    }

    func testOlderFilesStillDecode() throws {
        let old = """
        {"finalBoard":[{"characterId":"TFT19_Leona","items":[]}],"items":[],"traits":[{"name":"K/DA","numUnits":3}]}
        """
        let summary = try JSONDecoder().decode(RiotMatchSummary.self, from: Data(old.utf8))
        XCTAssertNil(summary.placement)
        XCTAssertNil(summary.level)
        XCTAssertNil(summary.traits.first?.style)
    }
}

final class MatchChoiceTests: XCTestCase {
    private func interval(_ from: Double, _ to: Double) -> DateInterval {
        DateInterval(start: RiotSample.start.addingTimeInterval(from * 60), duration: (to - from) * 60)
    }

    private func match(_ from: Double, _ to: Double, _ placement: Int) -> OwnMatch {
        OwnMatch(played: interval(from, to), summary: RiotMatchSummary(placement: placement))
    }

    func testPicksTheGreatestOverlap() {
        let best = MatchChoice.best(for: [interval(40, 70)], among: [match(0, 38, 1), match(41, 72, 2), match(75, 99, 3)])
        XCTAssertEqual(best?.summary.placement, 2)
    }

    func testRefusesWithoutARealOverlap() {
        XCTAssertNil(MatchChoice.best(for: [interval(40, 70)], among: []))
        XCTAssertNil(MatchChoice.best(for: [interval(40, 70)], among: [match(0, 38, 1), match(80, 99, 1)]))
        // The previous game ran a little into this recording.
        XCTAssertNil(MatchChoice.best(for: [interval(40, 70)], among: [match(5, 42, 1)]))
    }

    func testPartialRecordingsStillMatch() {
        // The app was opened late, the user watched on after being eliminated.
        XCTAssertNotNil(MatchChoice.best(for: [interval(25, 35)], among: [match(0, 35, 1)]))
        XCTAssertNotNil(MatchChoice.best(for: [interval(0, 40)], among: [match(0, 15, 8)]))
    }

    func testAllFilesOfAGameCountTogether() {
        // Alone, the short first file would fit the first match better.
        let files = [interval(28, 31), interval(33, 60)]
        let best = MatchChoice.best(for: files, among: [match(0, 31, 1), match(30, 60, 2)])
        XCTAssertEqual(best?.summary.placement, 2)
    }
}

final class RiotNamesTests: XCTestCase {
    private var names: RiotNames!

    override func setUpWithError() throws {
        names = RiotNames(try SetData.loadBundled())
    }

    func testEveryBundledIDFindsItself() throws {
        let data = try SetData.loadBundled()
        for champion in data.champions { XCTAssertEqual(names.champion(champion.id)?.id, champion.id) }
        for trait in data.traits { XCTAssertEqual(names.trait(trait.id)?.id, trait.id) }
    }

    func testOtherSpellings() {
        for id in ["TFT19_Ahri", "DA_19_Ahri", "DA_Ahri19", "tft19_ahri"] {
            XCTAssertEqual(names.champion(id)?.name, "Ahri", id)
        }
        XCTAssertEqual(names.champion("TFT19_MissFortune")?.id, "DA_MissFortune19")
        XCTAssertEqual(names.champion("TFT19_Seraphine")?.id, "DA_Seraphine19_Indie")
        XCTAssertEqual(names.trait("TFT19_KDA")?.id, "DA_KDA19")
        XCTAssertEqual(names.trait("K/DA")?.id, "DA_KDA19")
        XCTAssertEqual(names.trait("TFT19_Slayer")?.id, "DA_Mosher19")
    }

    func testDoesNotGuess() {
        // Two different champions are called Akali.
        XCTAssertNil(names.champion("TFT19_Akali"))
        XCTAssertNil(names.champion("TFT18_Ahri"))
        XCTAssertNil(names.champion("DA_Ahri18"))
        XCTAssertNil(names.champion("TFT19_Nobody"))
    }

    func testItemsHaveOfficialTaiwanNames() throws {
        let bundled = try SetData.loadBundledItemNames()
        XCTAssertGreaterThan(bundled.count, 150)
        for (id, name) in bundled { XCTAssertEqual(names.item(id), name, id) }
        for target in RiotNames.renamedItems.values {
            XCTAssertNotNil(names.item(target).range(of: "\\p{Han}", options: .regularExpression), target)
        }

        let spellings = [
            "DA_Deathblade": "死神之刃", "TFT_Item_Deathblade": "死神之刃",
            "TFT5_Item_DeathbladeRadiant": "聖光死神之刃", "DA_GiantSlayer_Radiant": "聖光巨人殺手",
            "TFT_Item_GuardianAngel": "夜色緣界", "TFT5_Item_GuardianAngelRadiant": "聖光夜色緣界",
            "TFT_Item_RapidFireCannon": "紅Buff", "DA_Artifact_RapidFireCannon": "衝擊火炮",
            "TFT_Item_RedBuff": "日炎斗篷", "DA_RedBuff": "紅Buff",
            "TFT_Item_RunaansHurricane": "海妖之怒", "TFT_Item_IonicSpark": "離子星火",
            "TFT_Item_FryingPan": "平底鍋", "TFT19_Item_OceanSongEmblemItem": "海灘流行樂徽章",
            "TFT_Item_NotReal": "Not Real"
        ]
        for (id, name) in spellings { XCTAssertEqual(names.item(id), name, id) }
    }

    func testPlainNames() {
        let expected = [
            "TFT19_Akali": "Akali", "DA_Ahri18": "Ahri", "DA_19_Ahri": "Ahri",
            "TFT_Item_InfinityEdge": "Infinity Edge", "TFT_Item_BFSword": "BF Sword",
            "TFT19_Item_KDAEmblem": "KDA Emblem", "Deathblade": "Deathblade", "": ""
        ]
        for (id, name) in expected { XCTAssertEqual(RiotNames.plainName(id), name) }
    }

    func testRounds() {
        XCTAssertEqual([1, 4, 5, 11, 12, 26].map(RiotNames.round), ["1-1", "1-4", "2-1", "2-7", "3-1", "5-1"])
        XCTAssertNil(RiotNames.round(0))
    }
}
