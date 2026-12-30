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
        XCTAssertEqual(data.trait(id: "DA_Collab19")?.hasEmblem, false)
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

    func testEverySummonComesFromATrait() {
        XCTAssertEqual(data.summons.count, 7)
        for summon in data.summons { XCTAssertNotNil(data.trait(id: summon.trait), summon.id) }
        XCTAssertTrue(Set(data.summons.map(\.id)).isDisjoint(with: data.champions.map(\.id)))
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
        XCTAssertEqual(data.trait(id: "DA_KDA19")?.isBand, true)
        XCTAssertEqual(data.trait(id: "DA_Renegade19")?.isBand, false)
    }
}
