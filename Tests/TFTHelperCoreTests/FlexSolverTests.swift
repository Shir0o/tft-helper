import XCTest
@testable import TFTHelperCore

final class FlexSolverTests: XCTestCase {
    private var setData: SetData!

    override func setUpWithError() throws {
        setData = try SetData.loadBundled()
    }

    func testSetDataLoadsVerifiedSet19RosterAndRecipes() {
        XCTAssertEqual(setData.setNumber, 19)
        XCTAssertEqual(setData.components.count, 8)
        XCTAssertEqual(setData.items.count, 36)
        XCTAssertGreaterThanOrEqual(setData.champions.count, 40)
        XCTAssertEqual(setData.traits.count, 50)

        let leona = setData.champion(id: "DA_Leona19")
        XCTAssertEqual(leona?.cost, 4)
        XCTAssertEqual(Set(leona?.traits ?? []), Set(["K/DA", "Bodyguard", "Manager"]))

        let mundo = setData.champion(id: "DA_DrMundo19")
        XCTAssertEqual(mundo?.cost, 5)
        XCTAssertEqual(Set(mundo?.traits ?? []), Set(["Record Mogul", "Manager"]))

        let ksante = setData.champion(id: "DA_KSante19")
        XCTAssertEqual(ksante?.cost, 3)
        XCTAssertEqual(Set(ksante?.traits ?? []), Set(["Heartsteel", "Bodyguard"]))

        let sona = setData.champion(id: "DA_Sona19")
        XCTAssertEqual(sona?.cost, 7)
        XCTAssertEqual(sona?.isUnlockable, true)
        XCTAssertEqual(Set(sona?.traits ?? []), Set(["Collab", "Producer"]))

        XCTAssertEqual(setData.trait(named: "Collab")?.breakpoints, [3, 5])
        XCTAssertEqual(setData.trait(named: "Manager")?.breakpoints, [2])
        XCTAssertEqual(setData.trait(named: "Bodyguard")?.breakpoints, [2, 4])
        XCTAssertEqual(setData.trait(named: "K/DA")?.breakpoints, [3, 5, 7])
        XCTAssertEqual(setData.trait(named: "Heartsteel")?.breakpoints, [3, 5, 7])
        XCTAssertEqual(setData.trait(named: "Record Mogul")?.breakpoints, [1])

        XCTAssertEqual(
            SetData.iconURL(forItemID: "DA_Deathblade").absoluteString,
            "https://ddragon.leagueoflegends.com/cdn/16.24.1/img/tft-item/DA_Deathblade.png"
        )
    }

    func testLeonaIsDoubleTraitSubstituteWithMundoAndKSante() {
        let plan = MatchPlan(
            collabUnits: ["DA_Ahri"],
            level: 3,
            heldUnits: ["DA_DrMundo19", "DA_KSante19"]
        )
        let result = FlexSolver(setData: setData).solve(plan: plan, preset: .balanced, maxBoards: 5)
        XCTAssertFalse(result.boards.isEmpty)

        var foundLeona = false
        for board in result.boards {
            let ids = Set(board.champions.map(\.id))
            XCTAssertTrue(ids.contains("DA_DrMundo19"))
            XCTAssertTrue(ids.contains("DA_KSante19"))

            for slot in board.slots {
                for substitute in slot.bestSubstitutes where substitute.champion.name == "Leona" {
                    let deltaTexts = substitute.traitDeltas.map(\.display)
                    if deltaTexts.contains("+Manager 2") && deltaTexts.contains("+Bodyguard 2") {
                        foundLeona = true
                        let manager = substitute.traitDeltas.first { $0.trait == "Manager" }
                        XCTAssertEqual(manager?.countBefore, 1)
                        XCTAssertEqual(manager?.countAfter, 2)
                        XCTAssertEqual(manager?.activeBefore, nil)
                        XCTAssertEqual(manager?.activeAfter, 2)
                        let bodyguard = substitute.traitDeltas.first { $0.trait == "Bodyguard" }
                        XCTAssertEqual(bodyguard?.countBefore, 1)
                        XCTAssertEqual(bodyguard?.countAfter, 2)
                        XCTAssertEqual(bodyguard?.activeAfter, 2)
                    }
                }
            }
        }
        XCTAssertTrue(foundLeona, "Expected Leona to be suggested as a +Manager 2 / +Bodyguard 2 substitute")
    }

    func testPresetsAreDeterministicAndReturnMultipleBoards() {
        let collab: Set<String> = [
            "DA_Leona19",
            "DA_Ahri",
            "DA_Kaisa19",
            "DA_Evelynn19",
            "DA_AkaliKDA19"
        ]
        let plan = MatchPlan(collabUnits: collab, level: 8)
        let solver = FlexSolver(setData: setData)

        for preset in FlexPreset.allCases {
            let first = solver.solve(plan: plan, preset: preset, maxBoards: 5)
            let second = solver.solve(plan: plan, preset: preset, maxBoards: 5)
            XCTAssertEqual(first.boards.map { $0.champions.map(\.id) }, second.boards.map { $0.champions.map(\.id) })
            XCTAssertGreaterThanOrEqual(first.boards.count, 3)
            XCTAssertLessThanOrEqual(first.boards.count, 5)
            for board in first.boards {
                XCTAssertEqual(board.slots.count, board.champions.count)
            }
        }
    }

    func testCollabBreakpointActivatesAtThree() {
        let plan = MatchPlan(
            collabUnits: ["DA_Ahri", "DA_Ashe", "DA_Annie"],
            level: 3
        )
        let result = FlexSolver(setData: setData).solve(plan: plan, preset: .collabTraitMax, maxBoards: 3)
        guard let board = result.boards.first else {
            return XCTFail("Expected at least one board")
        }
        XCTAssertEqual(board.champions.count, 3)
        let collab = board.activeTraits.first { $0.name == "Collab" }
        XCTAssertEqual(collab?.count, 3)
        XCTAssertEqual(collab?.activeBreakpoint, 3)
    }

    func testEmblemsAddBreakpointCounts() {
        let plan = MatchPlan(
            collabUnits: ["DA_Leona19", "DA_Ahri"],
            level: 2,
            emblems: ["K/DA": 1]
        )
        let result = FlexSolver(setData: setData).solve(plan: plan, preset: .balanced, maxBoards: 1)
        guard let board = result.boards.first else {
            return XCTFail("Expected a board")
        }
        let kda = board.activeTraits.first { $0.name == "K/DA" }
        XCTAssertEqual(kda?.count, 3)
        XCTAssertEqual(kda?.activeBreakpoint, 3)
    }

    func testSonaAutoIncludedAtLevelTenWithCollab() {
        let collab: Set<String> = ["DA_Ahri", "DA_Ashe", "DA_Annie"]
        let solver = FlexSolver(setData: setData)

        let levelEight = solver.solve(plan: MatchPlan(collabUnits: collab, level: 8), maxBoards: 3)
        let eightContainsSona = levelEight.boards.contains { board in
            board.champions.contains { $0.name == "Sona" }
        }
        XCTAssertFalse(eightContainsSona)

        let levelTen = solver.solve(plan: MatchPlan(collabUnits: collab, level: 10), maxBoards: 3)
        XCTAssertFalse(levelTen.boards.isEmpty)
        for board in levelTen.boards {
            XCTAssertTrue(board.champions.contains { $0.name == "Sona" })
            XCTAssertLessThanOrEqual(board.champions.count, 10)
        }

        let levelTenNoCollab = solver.solve(plan: MatchPlan(collabUnits: [], level: 10), maxBoards: 3)
        let containsSonaWithoutCollab = levelTenNoCollab.boards.contains { board in
            board.champions.contains { $0.name == "Sona" }
        }
        XCTAssertFalse(containsSonaWithoutCollab)
    }

    func testHighCostFlexFavorsHigherCostUnits() {
        let plan = MatchPlan(level: 6)
        let result = FlexSolver(setData: setData).solve(plan: plan, preset: .highCostFlex, maxBoards: 3)
        guard let board = result.boards.first else {
            return XCTFail("Expected a board")
        }
        XCTAssertEqual(board.champions.count, 6)
        let averageCost = Double(board.champions.map(\.cost).reduce(0, +)) / Double(board.champions.count)
        XCTAssertGreaterThanOrEqual(averageCost, 3.0)
    }
}
