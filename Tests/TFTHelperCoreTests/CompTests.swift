import XCTest
@testable import TFTHelperCore

final class CompTests: XCTestCase {
    private var directory: URL!
    private var store: CompStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("comps-\(UUID().uuidString)")
        store = CompStore(directoryURL: directory)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func hex(_ row: Int, _ col: Int) -> HexPosition { HexPosition(row: row, col: col) }

    // MARK: - Editing

    func testMovingOntoSomeoneSwapsThem() {
        let zoe = CompUnit(championId: "DA_Zoe19", position: hex(3, 0))
        let zac = CompUnit(championId: "DA_Zac19", position: hex(0, 3))
        var comp = Comp(name: "A", units: [zoe, zac])
        comp.move(zoe.id, to: hex(0, 3))
        XCTAssertEqual(comp.unit(at: hex(0, 3))?.id, zoe.id)
        XCTAssertEqual(comp.unit(at: hex(3, 0))?.id, zac.id)
        comp.move(zoe.id, to: hex(4, 0))
        XCTAssertEqual(comp.unit(at: hex(0, 3))?.id, zoe.id)
    }

    func testMovingOntoItselfChangesNothing() {
        let zoe = CompUnit(championId: "DA_Zoe19", position: hex(3, 0))
        var comp = Comp(name: "A", units: [zoe])
        let before = comp
        comp.move(zoe.id, to: hex(3, 0))
        XCTAssertEqual(comp, before)
    }

    func testItemStepsFollowTheirChampion() {
        let first = CompUnit(championId: "DA_Zoe19"), second = CompUnit(championId: "DA_Zoe19")
        var comp = Comp(
            name: "A", units: [first, second],
            itemPriority: [CompItemStep(itemId: "DA_BlueBuff", championId: "DA_Zoe19"), CompItemStep(itemId: "DA_LastWhisper")]
        )
        comp.setChampion("DA_Zac19", of: first.id)
        XCTAssertEqual(comp.itemPriority[0].championId, "DA_Zoe19", "The other Zoe still gets it")
        comp.setChampion("DA_Ziggs19", of: second.id)
        XCTAssertEqual(comp.itemPriority[0].championId, "DA_Ziggs19")
        comp.remove(second.id)
        XCTAssertEqual(comp.itemPriority.map(\.itemId), ["DA_LastWhisper"])
    }

    func testMoveStepStaysInBounds() {
        let steps = ["a", "b"].map { CompItemStep(itemId: $0) }
        var comp = Comp(name: "A", itemPriority: steps)
        comp.moveStep(steps[0].id, by: -1)
        XCTAssertEqual(comp.itemPriority.map(\.itemId), ["a", "b"])
        comp.moveStep(steps[0].id, by: 1)
        XCTAssertEqual(comp.itemPriority.map(\.itemId), ["b", "a"])
    }

    // MARK: - Files

    func testSavesLoadsAndListsNewestFirst() throws {
        XCTAssertEqual(store.list(), [], "No folder yet")
        let old = Comp(
            name: "Old", units: [CompUnit(championId: "DA_Zoe19", position: hex(1, 2), stars: 2, items: ["DA_BlueBuff"])],
            itemPriority: [CompItemStep(itemId: "DA_BlueBuff", championId: "DA_Zoe19")],
            notes: "n", source: "s", patch: "p", unsure: ["u"],
            createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1)
        )
        let new = Comp(name: "New", createdAt: Date(timeIntervalSince1970: 2), updatedAt: Date(timeIntervalSince1970: 2))
        try store.save(old)
        try store.save(new)
        try Data("not a comp".utf8).write(to: directory.appendingPathComponent("broken.json"))
        XCTAssertEqual(store.list(), [new, old])
        XCTAssertEqual(store.load(old.id), old)
        XCTAssertNil(store.load(UUID()))
    }

    func testDeletingRemovesTheFile() throws {
        let comp = Comp(name: "A")
        try store.save(comp)
        try store.moveToTrash(comp.id)
        XCTAssertEqual(store.list(), [])
    }
}

final class CompCatalogTests: XCTestCase {
    private var catalog: CompCatalog!

    override func setUpWithError() throws {
        catalog = try CompCatalog.loadBundled()
    }

    private func champion(_ name: String) -> String? {
        if case .found(let entry) = catalog.findChampion(name) { return entry.id }
        return nil
    }

    private func item(_ name: String) -> String? {
        if case .found(let entry) = catalog.findItem(name) { return entry.id }
        return nil
    }

    func testFindsChampionsByEitherNameOrID() {
        for name in ["K'Sante", "ksante", "卡桑帝", "DA_KSante19"] {
            XCTAssertEqual(champion(name), "DA_KSante19", name)
        }
        XCTAssertEqual(champion("Dr Mundo"), "DA_DrMundo19")
        XCTAssertEqual(champion("Nunu & Willump"), "DA_Nunu19")
        XCTAssertEqual(champion("Ahri"), "DA_19_Ahri")
        XCTAssertEqual(champion("睿娜妲．格萊斯克"), "DA_RenataGlasc19")
    }

    func testEveryListedNameFindsItsEntry() {
        XCTAssertEqual(catalog.champions.count, 94)
        for entry in catalog.champions {
            for name in [entry.id, entry.name, entry.nameZh] { XCTAssertEqual(champion(name), entry.id, name) }
        }
        for entry in catalog.items {
            for name in [entry.id, entry.name, entry.nameZh] { XCTAssertEqual(item(name), entry.id, name) }
        }
    }

    func testTheTwoAkaliMustBeToldApart() {
        guard case .ambiguous(let entries) = catalog.findChampion("Akali") else { return XCTFail("Not ambiguous") }
        XCTAssertEqual(Set(entries.map(\.name)), ["Akali (K/DA)", "Akali (True Damage)"])
        XCTAssertEqual(champion("Akali (K/DA)"), "DA_AkaliKDA19")
        XCTAssertEqual(champion("Akali True Damage"), "DA_Akali_TrueDamage19")
    }

    func testFindsItemsAsPlayersWriteThem() {
        let expected = [
            "Infinity Edge": "DA_InfinityEdge",
            "無盡之刃": "DA_InfinityEdge",
            "Guinsoo's Rageblade": "DA_GuinsoosRageblade",
            "Radiant Bloodthirster": "DA_BloodthirsterRadiant",
            "Rapid Firecannon": "DA_Artifact_RapidFireCannon",
            "Mittens": "DA_Artifact_Mittens",
            "B.F. Sword": "DA_Component_BFSword",
            "Slayer Emblem": "DA_Mosher19_Emblem",
            "Rock Emblem": "DA_DemonVision19_Emblem",
            "搖滾樂徽章": "DA_DemonVision19_Emblem",
            "Prodigy Emblem": "TFT_Emblem_CHANGEME",
            "Red Buff": "DA_RedBuff"
        ]
        for (name, id) in expected { XCTAssertEqual(item(name), id, name) }
        XCTAssertNil(item("Reforger"), "Not something a champion holds")
    }

    func testAMisspelledNameGetsTheClosestOnes() {
        guard case .unknown(let entries) = catalog.findChampion("Mordekaizer") else { return XCTFail("Found") }
        XCTAssertEqual(entries.first?.id, "DA_Mordekaiser19")
        XCTAssertEqual(catalog.findChampion(""), .unknown([]))
    }

    func testFilterSearchesBothNames() {
        XCTAssertEqual(CompCatalog.filter(catalog.champions, by: "zo").map(\.id), ["DA_Zoe19"])
        XCTAssertEqual(CompCatalog.filter(catalog.items, by: "無盡之刃").count, 2)
        XCTAssertEqual(CompCatalog.filter(catalog.items, by: " ").count, catalog.items.count)
    }
}
