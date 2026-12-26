import XCTest
@testable import TFTHelperCore

final class TeamTests: XCTestCase {
    private var data: SetData!

    override func setUpWithError() throws {
        data = try SetData.loadBundled()
    }

    private func team(_ names: [String], size: Int? = nil) -> Team {
        var team = Team()
        if let size { team.setSize(size) }
        for name in names {
            XCTAssertTrue(team.toggle("DA_\(name)19"), name)
        }
        return team
    }

    private func count(_ trait: String, in team: Team) -> TraitCount? {
        data.traitCounts(for: team).first { $0.id == trait }
    }

    // MARK: - Team

    func testToggleAddsToFirstFreeHexAndRemoves() {
        var team = team(["Gragas", "Taric", "Thresh"])
        XCTAssertEqual(team.positions["DA_Taric19"], HexPosition(row: 0, col: 1))
        XCTAssertTrue(team.toggle("DA_Taric19"))
        XCTAssertFalse(team.contains("DA_Taric19"))
        XCTAssertTrue(team.toggle("DA_Vayne19"))
        XCTAssertEqual(team.positions["DA_Vayne19"], HexPosition(row: 0, col: 1))
    }

    func testFullTeamRejectsNewChampions() {
        var team = team(["Gragas", "Taric"], size: 2)
        XCTAssertTrue(team.isFull)
        XCTAssertFalse(team.toggle("DA_Thresh19"))
        XCTAssertFalse(team.contains("DA_Thresh19"))
        XCTAssertTrue(team.toggle("DA_Taric19"), "removing works when full")
    }

    func testMoveSwapsWhenOccupied() {
        var team = team(["Gragas", "Taric"])
        team.move("DA_Gragas19", to: HexPosition(row: 0, col: 1))
        XCTAssertEqual(team.positions["DA_Gragas19"], HexPosition(row: 0, col: 1))
        XCTAssertEqual(team.positions["DA_Taric19"], HexPosition(row: 0, col: 0))
        team.move("DA_Gragas19", to: HexPosition(row: 3, col: 6))
        XCTAssertEqual(team.positions["DA_Gragas19"], HexPosition(row: 3, col: 6))

        let before = team
        team.move("DA_Gragas19", to: HexPosition(row: 4, col: 0))
        team.move("DA_Vayne19", to: HexPosition(row: 0, col: 0))
        XCTAssertEqual(team, before)
    }

    func testSizeIsClamped() {
        var team = Team()
        XCTAssertEqual(team.size, 8)
        team.setSize(0)
        XCTAssertEqual(team.size, 1)
        team.setSize(99)
        XCTAssertEqual(team.size, 10)
        team = self.team(["Gragas", "Taric", "Thresh"])
        team.setSize(1)
        XCTAssertEqual(team.size, 3)
    }

    func testCollabIsLimitedToSix() {
        var team = Team()
        let ids = data.champions.prefix(7).map(\.id)
        for id in ids.prefix(6) {
            XCTAssertTrue(team.toggleCollab(id))
        }
        XCTAssertFalse(team.toggleCollab(ids[6]))
        XCTAssertEqual(team.collab, Array(ids.prefix(6)))
        XCTAssertTrue(team.toggleCollab(ids[0]))
        XCTAssertTrue(team.toggleCollab(ids[6]))
        XCTAssertEqual(team.collab, Array(ids.dropFirst()))
    }

    func testEmblemsAreClampedWithoutZeroEntries() {
        var team = Team()
        team.setEmblems("DA_Renegade19", 20)
        XCTAssertEqual(team.emblems, ["DA_Renegade19": 9])
        team.setEmblems("DA_Renegade19", -1)
        XCTAssertEqual(team.emblems, [:])
    }

    func testClearKeepsCollabAndSize() {
        var team = team(["Gragas"], size: 5)
        team.toggleCollab("DA_Jinx19")
        team.setEmblems("DA_Renegade19", 1)
        team.clear()
        XCTAssertTrue(team.positions.isEmpty)
        XCTAssertTrue(team.emblems.isEmpty)
        XCTAssertEqual(team.collab, ["DA_Jinx19"])
        XCTAssertEqual(team.size, 5)
    }

    func testRoundTripsThroughJSON() throws {
        var team = team(["Gragas", "Taric"], size: 6)
        team.toggleCollab("DA_Jinx19")
        team.setEmblems("DA_Renegade19", 2)
        var decoded = try JSONDecoder().decode(Team.self, from: JSONEncoder().encode(team))
        decoded.sanitize(for: data)
        XCTAssertEqual(decoded, team)
    }

    private func decode(
        positions: [String: HexPosition], collab: [String], emblems: [String: Int], size: Int
    ) throws -> Team {
        struct Saved: Encodable {
            let positions: [String: HexPosition]
            let collab: [String]
            let emblems: [String: Int]
            let size: Int
            let stars = ["DA_Gragas19": 7, "DA_Nobody19": 2]
        }
        let saved = Saved(positions: positions, collab: collab, emblems: emblems, size: size)
        return try JSONDecoder().decode(Team.self, from: JSONEncoder().encode(saved))
    }

    private func assertInvariants(_ team: Team, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThanOrEqual(team.positions.count, team.size, file: file, line: line)
        XCTAssertTrue((Team.minSize...Team.maxSize).contains(team.size), file: file, line: line)
        XCTAssertEqual(Set(team.positions.values).count, team.positions.count, file: file, line: line)
        XCTAssertTrue(team.positions.values.allSatisfy(HexPosition.all.contains), file: file, line: line)
    }

    func testSanitizeRepairsDuplicateAndOutOfRangeHexes() throws {
        var team = try decode(
            positions: [
                "DA_Gragas19": HexPosition(row: 0, col: 0),
                "DA_Taric19": HexPosition(row: 0, col: 0),
                "DA_Thresh19": HexPosition(row: 9, col: -1),
                "DA_Nobody19": HexPosition(row: 0, col: 1),
            ],
            collab: ["DA_Nobody19", "DA_Jinx19", "DA_Jinx19"],
            emblems: ["DA_Nothing": 1, SetData.collabTraitID: 2, "DA_Renegade19": 40, "DA_Jazz19": 0],
            size: 0
        )
        team.sanitize(for: data)
        assertInvariants(team)
        XCTAssertEqual(Set(team.positions.keys), ["DA_Gragas19", "DA_Taric19", "DA_Thresh19"])
        XCTAssertEqual(team.positions["DA_Gragas19"], HexPosition(row: 0, col: 0))
        XCTAssertEqual(team.collab, ["DA_Jinx19"])
        XCTAssertEqual(team.stars, ["DA_Gragas19": 3])
        XCTAssertEqual(team.emblems, ["DA_Renegade19": 9])
        XCTAssertEqual(team.size, 3)
    }

    func testSanitizeDropsChampionsBeyondMaximum() throws {
        let champions = data.champions.prefix(14)
        var team = try decode(
            positions: Dictionary(uniqueKeysWithValues: zip(champions.map(\.id), HexPosition.all)),
            collab: champions.map(\.id),
            emblems: [:],
            size: 50
        )
        team.sanitize(for: data)
        assertInvariants(team)
        XCTAssertEqual(Set(team.positions.keys), Set(champions.prefix(10).map(\.id)))
        XCTAssertEqual(team.collab, champions.prefix(6).map(\.id))
        XCTAssertEqual(team.size, 10)
    }

    // MARK: - Traits

    func testExampleTeam() {
        let team = team(["Gragas", "Taric", "Thresh", "Nunu", "Nidalee", "Graves", "Locke", "Vayne"])
        XCTAssertEqual(count("DA_DemonVision19", in: team)?.count, 2)
        XCTAssertEqual(count("DA_DemonVision19", in: team)?.tier, .inactive)
        XCTAssertEqual(count("DA_Juggernaut19", in: team)?.tier, .bronze)
        XCTAssertEqual(count("DA_Frontman19", in: team)?.count, 2)
        XCTAssertEqual(count("DA_Nunu19_UniqueTrait", in: team)?.tier, .unique)
    }

    func testKDACountsStarLevels() {
        var team = team(["Gragas", "Leona"])
        XCTAssertEqual(count("DA_KDA19", in: team)?.count, 2)
        team.setStars("DA_Gragas19", 3)
        team.setStars("DA_Leona19", 2)
        XCTAssertEqual(count("DA_KDA19", in: team)?.count, 5)
        XCTAssertEqual(count("DA_KDA19", in: team)?.tier, .silver)
        XCTAssertEqual(count("DA_Juggernaut19", in: team)?.count, 1, "other traits count units")
        team.setStars("DA_Vayne19", 3) // not on the team
        team.setStars("DA_Leona19", 9)
        XCTAssertEqual(team.stars, ["DA_Gragas19": 3, "DA_Leona19": 3])
        team.remove("DA_Gragas19")
        XCTAssertEqual(team.stars, ["DA_Leona19": 3])
    }

    func testBaronTakesTwoSlotsAndSonaNone() {
        var team = team(["Gragas", "Taric"], size: 3)
        XCTAssertFalse(team.hasRoom(for: "DA_BaronNashor19"))
        XCTAssertFalse(team.toggle("DA_BaronNashor19"))
        XCTAssertTrue(team.toggle("DA_Vayne19"))
        XCTAssertTrue(team.isFull)
        XCTAssertTrue(team.toggle("DA_Sona19"), "Sona fits on a full team")
        XCTAssertEqual(team.slotsUsed, 3)
        team.remove("DA_Vayne19")
        team.remove("DA_Taric19")
        XCTAssertTrue(team.toggle("DA_BaronNashor19"))
        XCTAssertEqual(team.slotsUsed, 3)
        team.setSize(1)
        XCTAssertEqual(team.size, 3)
    }

    func testSonaJoinsTheChosenBand() {
        var team = team(["Taric"])
        team.setSonaBand("DA_OceanSong19")
        XCTAssertNil(team.sonaBand, "needs Sona")
        team.toggle("DA_Sona19")
        team.setSonaBand("DA_OceanSong19")
        XCTAssertEqual(count("DA_OceanSong19", in: team)?.count, 2)
        team.toggle("DA_Sona19")
        XCTAssertNil(team.sonaBand)
        team.toggle("DA_Sona19")
        team.setSonaBand("DA_Renegade19") // not a band
        team.sanitize(for: data)
        XCTAssertNil(team.sonaBand)
    }

    func testCollabIsNotDoubleCountedForSona() {
        var team = team(["Sona", "Jinx"])
        XCTAssertEqual(count(SetData.collabTraitID, in: team)?.count, 1)
        team.toggleCollab("DA_Sona19")
        team.toggleCollab("DA_Jinx19")
        team.toggleCollab("DA_Taric19") // not on the team
        XCTAssertEqual(count(SetData.collabTraitID, in: team)?.count, 2)
    }

    func testEmblemsAndBreakpoints() {
        var team = team(["Graves"])
        var renegade = count("DA_Renegade19", in: team)
        XCTAssertEqual(renegade?.tier, .inactive)
        XCTAssertEqual(renegade?.isActive, false)
        XCTAssertNil(renegade?.activeBreakpoint)
        XCTAssertEqual(renegade?.nextBreakpoint, 2)

        team.setEmblems("DA_Renegade19", 2)
        renegade = count("DA_Renegade19", in: team)
        XCTAssertEqual(renegade?.count, 3)
        XCTAssertEqual(renegade?.activeBreakpoint, 3)
        XCTAssertEqual(renegade?.nextBreakpoint, 4)

        team.setEmblems("DA_Renegade19", 5)
        renegade = count("DA_Renegade19", in: team)
        XCTAssertEqual(renegade?.tier, .gold)
        XCTAssertNil(renegade?.nextBreakpoint)

        team.setEmblems("DA_Jazz19", 1)
        XCTAssertEqual(count("DA_Jazz19", in: team)?.count, 1, "emblem without a champion")
    }

    func testUniqueAndSingleBreakpointTiers() {
        let team = team(["DrMundo", "Jax", "Vi"])
        XCTAssertEqual(count("DA_DrMundo19_UniqueTrait", in: team)?.tier, .unique)
        XCTAssertEqual(count("DA_EDM19", in: team)?.tier, .gold)
    }

    func testSortOrder() {
        // Juggernaut 2 (active), Disco (unique), then inactive ones in set order.
        let team = team(["Gragas", "Taric", "Nunu"])
        let ids = data.traitCounts(for: team).map(\.id)
        XCTAssertEqual(ids.prefix(2), ["DA_Juggernaut19", "DA_Nunu19_UniqueTrait"])
        XCTAssertEqual(Set(ids.dropFirst(2)), ["DA_KDA19", "DA_OceanSong19", "DA_Frontman19"])
        XCTAssertTrue(data.traitCounts(for: Team()).isEmpty)
    }

    func testSortedTeam() {
        let team = team(["Nunu", "Vayne", "Taric", "Gragas", "Graves"])
        XCTAssertEqual(
            data.sortedTeam(team).map(\.id),
            ["DA_Taric19", "DA_Gragas19", "DA_Graves19", "DA_Vayne19", "DA_Nunu19"]
        )
    }
}
