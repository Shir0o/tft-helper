import XCTest
@testable import TFTHelperCore

final class SetDataTests: XCTestCase {
    private var data: SetData!

    override func setUpWithError() throws {
        data = try SetData.loadBundled()
    }

    func testRosterLoads() {
        XCTAssertEqual(data.setNumber, 19)
        XCTAssertEqual(data.champions.count, 94)
        XCTAssertEqual(data.traits.count, 47)
        XCTAssertEqual(Set(data.champions.map(\.id)).count, data.champions.count)
        XCTAssertEqual(Set(data.traits.map(\.id)).count, data.traits.count)
        XCTAssertEqual(Set(data.champions.map(\.cost)), [1, 2, 3, 4, 5, 7])
        XCTAssertEqual(data.champion(id: "DA_Gragas19")?.nameZh, "古拉格斯")
        XCTAssertNil(data.champion(id: "da_gragas19"))
        XCTAssertEqual(data.trait(id: "DA_OceanSong19")?.nameZh, "海灘流行樂")
        XCTAssertEqual(data.trait(id: "DA_Renegade19")?.nameZh, "叛徒")
        XCTAssertEqual(data.traits.filter(\.hasEmblem).count, 20)
        XCTAssertEqual(data.trait(id: "DA_DemonVision19")?.hasEmblem, true)
        XCTAssertEqual(data.trait(id: SetData.collabTraitID)?.hasEmblem, false)
    }

    func testEveryImageResolves() {
        for name in data.champions.map(\.image) + data.traits.map(\.image) {
            let url = SetData.imageURL(name)
            XCTAssertNotNil(url, name)
            XCTAssertTrue(url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false, name)
        }
        XCTAssertNil(SetData.imageURL("c-nobody"))
    }

    func testEveryChampionTraitExists() {
        for champion in data.champions {
            XCTAssertFalse(champion.traits.isEmpty, champion.id)
            for id in champion.traits {
                XCTAssertNotNil(data.trait(id: id), "\(champion.id): \(id)")
            }
        }
    }

    func testEveryTraitIsReachable() {
        let used = Set(data.champions.flatMap(\.traits))
        XCTAssertEqual(used, Set(data.traits.map(\.id)))
    }

    /// Spot checks against the official 16.24 table.
    func testOfficialTraitData() {
        XCTAssertEqual(data.trait(id: "DA_KDA19")?.breakpoints, [3, 5, 7, 10, 13, 15, 21])
        XCTAssertEqual(data.trait(id: "DA_OceanSong19")?.breakpoints, [3, 5, 7])
        XCTAssertEqual(data.champion(id: "DA_Gragas19")?.traits, ["DA_KDA19", "DA_Juggernaut19"])
        XCTAssertEqual(data.champion(id: "DA_Jinx19")?.traits, ["DA_IonicSpark19", "DA_Hitmaker19"])
        XCTAssertTrue(data.bands.contains { $0.id == "DA_KDA19" })
        XCTAssertFalse(data.bands.contains { $0.id == "DA_Renegade19" || $0.isUnique })
    }

    func testOnlySonaHasInnateCollab() {
        let innate = data.champions.filter { $0.traits.contains(SetData.collabTraitID) }
        XCTAssertEqual(innate.map(\.id), ["DA_Sona19"])
    }

    func testFilters() {
        let all = data.champions(cost: nil, traitID: nil, collab: [])
        XCTAssertEqual(all.count, data.champions.count)
        XCTAssertEqual(all.map(\.cost), all.map(\.cost).sorted())
        let ones = data.champions.filter { $0.cost == 1 }
        XCTAssertEqual(data.champions(cost: 1, traitID: nil, collab: []), ones)
        XCTAssertEqual(
            data.champions(cost: nil, traitID: "DA_OceanSong19", collab: []).map(\.id),
            ["DA_Taric19", "DA_Zoe19", "DA_Ashe19", "DA_Renekton19", "DA_Syndra19", "DA_Graves19", "DA_Zac19", "DA_Taliyah19"]
        )
        XCTAssertEqual(
            data.champions(cost: 5, traitID: "DA_OceanSong19", collab: []).map(\.id),
            ["DA_Taliyah19"]
        )
        let collab = ["DA_Jinx19", "DA_Taric19"]
        XCTAssertEqual(
            data.champions(cost: nil, traitID: SetData.collabTraitID, collab: collab).map(\.id),
            ["DA_Taric19", "DA_Jinx19", "DA_Sona19"]
        )
        // The picked collaborators only affect the Collab filter.
        XCTAssertEqual(
            data.champions(cost: nil, traitID: "DA_OceanSong19", collab: collab).count, 8
        )
    }
}
