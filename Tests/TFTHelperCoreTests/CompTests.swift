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
        var comp = Comp(name: "A", itemPriority: steps, augmentTypes: [.econ, .combat])
        comp.itemPriority.move(steps[0].id, by: -1)
        XCTAssertEqual(comp.itemPriority.map(\.itemId), ["a", "b"])
        comp.itemPriority.move(steps[0].id, by: 1)
        XCTAssertEqual(comp.itemPriority.map(\.itemId), ["b", "a"])
        comp.augmentTypes.move(.combat, by: -1)
        XCTAssertEqual(comp.augmentTypes, [.combat, .econ])
    }

    func testAlternativesAndSwapsFollowTheirChampion() {
        let zoe = CompUnit(championId: "DA_Zoe19")
        var comp = Comp(
            name: "A", units: [zoe],
            altItems: [CompAltItem(itemId: "DA_BlueBuff", championId: "DA_Zoe19"), CompAltItem(itemId: "DA_RedBuff")],
            lateUnits: [CompSwap(championId: "DA_Smeech19", level: 9, replaces: "DA_Zoe19")],
            flexUnits: [CompSwap(championId: "DA_Zac19", replaces: "DA_Zoe19")]
        )
        comp.setChampion("DA_Ziggs19", of: zoe.id)
        XCTAssertEqual(comp.altItems.map(\.championId), ["DA_Ziggs19", nil])
        XCTAssertEqual((comp.lateUnits + comp.flexUnits).map(\.replaces), ["DA_Ziggs19", "DA_Ziggs19"])
        comp.remove(zoe.id)
        XCTAssertEqual(comp.altItems.map(\.itemId), ["DA_RedBuff"])
        XCTAssertEqual((comp.lateUnits + comp.flexUnits).map(\.replaces), [nil, nil])
    }

    func testTidyDropsEmptyAugments() {
        var comp = Comp(name: " A ", augments: ["", " 潘朵拉的板凳 ", " "].map { CompAugment(name: $0) })
        comp.tidy()
        XCTAssertEqual(comp.name, "A")
        XCTAssertEqual(comp.augments.map(\.name), ["潘朵拉的板凳"])
    }

    // MARK: - Files

    func testSavesLoadsAndListsNewestFirst() throws {
        XCTAssertEqual(store.list(), [], "No folder yet")
        let old = Comp(
            name: "Old", units: [CompUnit(championId: "DA_Zoe19", position: hex(1, 2), stars: 2, items: ["DA_BlueBuff"])],
            itemPriority: [CompItemStep(itemId: "DA_BlueBuff", championId: "DA_Zoe19")],
            componentPriority: [CompItemStep(itemId: "DA_Component_RecurveBow", count: 2)],
            altItems: [CompAltItem(itemId: "DA_LastWhisper", championId: "DA_Zoe19", when: "w")],
            earlyUnits: [CompUnit(championId: "DA_Zac19")],
            lateUnits: [CompSwap(championId: "DA_Smeech19", level: 9, replaces: "DA_Zoe19", items: ["DA_BlueBuff"])],
            flexUnits: [CompSwap(championId: "DA_Ziggs19", note: "f")],
            augments: [CompAugment(name: "a")], augmentTypes: [.items, .econ],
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

    /// As 1.1.0 wrote it, before comps had augments.
    func testLoadsCompsSavedBeforeAugments() throws {
        let id = "11111111-2222-3333-4444-555555555555"
        try store.createDirectory()
        try Data("""
        {
          "createdAt" : "2026-12-30T08:00:00Z",
          "id" : "\(id)",
          "itemPriority" : [
            { "championId" : "DA_Zoe19", "id" : "11111111-2222-3333-4444-666666666666", "itemId" : "DA_BlueBuff" }
          ],
          "name" : "Old",
          "notes" : "",
          "units" : [
            {
              "championId" : "DA_Zoe19",
              "id" : "11111111-2222-3333-4444-777777777777",
              "items" : [ "DA_BlueBuff" ],
              "position" : { "col" : 0, "row" : 3 }
            }
          ],
          "unsure" : [ ],
          "updatedAt" : "2026-12-30T08:00:00Z"
        }
        """.utf8).write(to: directory.appendingPathComponent("\(id).json"))
        let comp = try XCTUnwrap(store.list().first)
        XCTAssertEqual(comp.name, "Old")
        XCTAssertEqual(comp.units.first?.position, hex(3, 0))
        XCTAssertEqual(comp.componentPriority, [])
        XCTAssertEqual(comp.altItems, [])
        XCTAssertTrue(comp.earlyUnits.isEmpty && comp.lateUnits.isEmpty && comp.flexUnits.isEmpty)
        XCTAssertEqual(comp.augments, [])
        XCTAssertEqual(comp.augmentTypes, [])
        try store.save(comp)
        XCTAssertEqual(store.list(), [comp])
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
        XCTAssertEqual(catalog.champions.count, 94 + 7)
        for entry in catalog.champions {
            for name in [entry.id, entry.name, entry.nameZh] { XCTAssertEqual(champion(name), entry.id, name) }
        }
        for entry in catalog.items {
            for name in [entry.id, entry.name, entry.nameZh] { XCTAssertEqual(item(name), entry.id, name) }
        }
    }

    /// Units that a trait puts on the board take a hex like a champion.
    func testFindsSummonedUnits() {
        XCTAssertEqual(champion("Infernal Idol"), "TFT19_Demonvision_InfernalIdol")
        XCTAssertEqual(champion("煉獄偶像"), "TFT19_Demonvision_InfernalIdol")
        for name in ["Maracas", "maracas", "沙鈴"] { XCTAssertEqual(champion(name), "TFT19_Maracas", name) }
        XCTAssertEqual(champion("Ukelele"), champion("Ukulele"))
        XCTAssertEqual(champion("Steel Drums"), "TFT19_SteelDrums")
        XCTAssertEqual(catalog.championName("TFT19_Maracas"), "沙鈴")
        XCTAssertEqual(catalog.summoningTrait(of: "TFT19_Maracas")?.name, "Beach Pop")
        XCTAssertNil(catalog.summoningTrait(of: "DA_Zoe19"))
        XCTAssertNil(catalog.champions.last?.cost, "Summoned units come last")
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
        XCTAssertEqual(catalog.components.count, 10)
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
