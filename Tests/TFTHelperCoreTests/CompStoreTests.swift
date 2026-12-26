import XCTest
@testable import TFTHelperCore

final class CompStoreTests: XCTestCase {
    private var setData: SetData!
    private var tempDirectory: URL!

    override func setUpWithError() throws {
        setData = try SetData.loadBundled()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tft-helper-comp-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
    }

    func testStaticBuildCountAndPriorityRecipes() throws {
        let comp = Comp(
            name: "Test Comp",
            itemPriority: ["DA_Deathblade", "DA_InfinityEdge", "DA_RabadonsDeathcap"]
        )
        let items = CompCalculator.priorityItems(for: comp, setData: setData)
        XCTAssertEqual(items.map(\.order), [1, 2, 3])
        XCTAssertEqual(items[0].name, "Deathblade")
        XCTAssertEqual(items[0].recipeText, "B.F. Sword + B.F. Sword")
        XCTAssertEqual(items[2].name, "Rabadon's Deathcap")
        XCTAssertEqual(items[2].recipeText, "Needlessly Large Rod + Needlessly Large Rod")

        let count = CompCalculator.buildCount(for: comp, setData: setData)
        XCTAssertEqual(count.totalComponents, 6)
        XCTAssertEqual(count.count(for: "DA_Component_BFSword", in: setData), 3)
        XCTAssertEqual(count.count(for: "DA_Component_SparringGloves", in: setData), 1)
        XCTAssertEqual(count.count(for: "DA_Component_NeedlesslyLargeRod", in: setData), 2)
        XCTAssertEqual(count.summary(in: setData), "Sword ×3 · Rod ×2 · Gloves ×1")
    }

    func testStorePersistsAndReloadsComps() throws {
        let databaseURL = tempDirectory.appendingPathComponent("comps.json")
        let store = try CompStore(databaseURL: databaseURL)
        let comp = Comp(
            name: "K/DA Leona",
            units: [CompUnit(championId: "DA_Leona19", championName: "Leona", position: 0)],
            itemPriority: ["DA_Deathblade"]
        )
        try store.add(comp)
        XCTAssertEqual(store.comps.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: databaseURL.path))

        let reloaded = try CompStore(databaseURL: databaseURL)
        XCTAssertEqual(reloaded.comps.count, 1)
        XCTAssertEqual(reloaded.comps.first?.id, comp.id)
        XCTAssertEqual(reloaded.comps.first?.name, "K/DA Leona")
        XCTAssertEqual(reloaded.comps.first?.itemPriority, ["DA_Deathblade"])

        try reloaded.remove(id: comp.id)
        let emptyReload = try CompStore(databaseURL: databaseURL)
        XCTAssertTrue(emptyReload.comps.isEmpty)
    }

    func testTeamCodeParsesChunksAndBuildsComp() throws {
        let customSet = SetData(
            setNumber: 19,
            name: "Test Set",
            patch: "16.24.1",
            champions: [
                TFTChampion(id: "DA_Leona19", name: "Leona", cost: 4, traits: ["K/DA"], teamPlannerCode: "856"),
                TFTChampion(id: "DA_Ahri19", name: "Ahri", cost: 4, traits: ["K/DA"], teamPlannerCode: "912")
            ],
            traits: [TFTTrait(id: "DA_KDA19", name: "K/DA", breakpoints: [3, 5, 7])],
            components: [],
            items: []
        )
        let rawCode = "02358390000TFTSet19"
        let parsed = TeamCode.parse(rawCode, setData: customSet)
        XCTAssertEqual(parsed.prefix, "02")
        XCTAssertEqual(parsed.setId, "TFTSet19")
        XCTAssertEqual(parsed.chunkSize, 3)
        XCTAssertEqual(parsed.numericCodes, [856, 912])
        XCTAssertEqual(parsed.championIds, ["DA_Leona19", "DA_Ahri19"])

        let comp = TeamCode.makeComp(from: rawCode, setData: customSet, name: "K/DA Core")
        XCTAssertEqual(comp.name, "K/DA Core")
        XCTAssertEqual(comp.rawTeamCode, rawCode)
        XCTAssertEqual(comp.parsedChampionIds, ["DA_Leona19", "DA_Ahri19"])
        XCTAssertEqual(comp.units.map(\.championId), ["DA_Leona19", "DA_Ahri19"])
        XCTAssertEqual(comp.units.map(\.championName), ["Leona", "Ahri"])
    }

    func testInvalidTeamCodeIsGracefullyStoredWithRawCode() throws {
        let databaseURL = tempDirectory.appendingPathComponent("comps.json")
        let store = try CompStore(databaseURL: databaseURL)
        let raw = "not-a-valid-team-code"
        let comp = try store.importTeamCode(raw, setData: setData, name: "Manual Paste")
        XCTAssertEqual(comp.rawTeamCode, raw)
        XCTAssertEqual(comp.name, "Manual Paste")
        XCTAssertNotNil(comp.notes)
        XCTAssertEqual(store.comps.count, 1)
        XCTAssertEqual(store.comps.first?.rawTeamCode, raw)
    }

    func testJSONPayloadTeamCodeParsesKnownChampions() throws {
        let raw = "{\"champions\":[\"DA_Leona19\",\"DA_DrMundo19\"]}"
        let parsed = TeamCode.parse(raw, setData: setData)
        XCTAssertEqual(parsed.championIds, ["DA_Leona19", "DA_DrMundo19"])
        let comp = TeamCode.makeComp(from: raw, setData: setData)
        XCTAssertEqual(comp.parsedChampionIds, ["DA_Leona19", "DA_DrMundo19"])
    }
}
