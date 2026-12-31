import XCTest
@testable import TFTHelperCore

final class CompNameFinderTests: XCTestCase {
    private var finder: CompNameFinder!

    override func setUpWithError() throws {
        finder = CompNameFinder(catalog: try CompCatalog.loadBundled())
    }

    private func names(_ text: String, champions: [String] = []) -> [CompNameFinder.Piece] {
        let comp = Comp(name: "A", units: champions.map { CompUnit(championId: $0) })
        return finder.pieces(in: text, of: comp).filter {
            if case .name = $0 { return true }
            return false
        }
    }

    func testFindsChampionsItemsAndComponents() {
        XCTAssertEqual(
            finder.pieces(in: "・阿璃：藍Buff＝女神之淚＋女神之淚\n2星K'Sante", of: Comp(name: "A")),
            [
                .text("・"), .name("阿璃", .champion("DA_19_Ahri")), .text("："),
                .name("藍Buff", .item("DA_BlueBuff")), .text("＝"),
                .name("女神之淚", .item("DA_Component_TearOfTheGoddess")), .text("＋"),
                .name("女神之淚", .item("DA_Component_TearOfTheGoddess")), .text("\n2星"),
                .name("K'Sante", .champion("DA_KSante19"))
            ]
        )
    }

    func testFindsSummons() {
        XCTAssertEqual(names("放煉獄偶像"), [.name("煉獄偶像", .champion("TFT19_Demonvision_InfernalIdol"))])
    }

    func testTakesTheLongestName() {
        XCTAssertEqual(names("聖光藍Buff").count, 1)
        XCTAssertNotEqual(names("聖光藍Buff"), [.name("藍Buff", .item("DA_BlueBuff"))])
    }

    func testLeavesWordsAlone() {
        XCTAssertEqual(names("Vision, Zoey, AVi"), [])
        XCTAssertEqual(names("Vi 和 Zoe").count, 2)
    }

    /// 關 is Gwen, and also in 關鍵.
    func testOneCharacterNamesNeedTheirChampionInTheComp() {
        XCTAssertEqual(names("解鎖汎，這是關鍵"), [])
        XCTAssertEqual(names("解鎖汎，這是關鍵", champions: ["DA_Vayne19"]), [.name("汎", .champion("DA_Vayne19"))])
    }

    func testSharedNamesNeedTheirChampionInTheComp() {
        XCTAssertEqual(names("阿卡莉是上限"), [])
        XCTAssertEqual(
            names("阿卡莉是上限", champions: ["DA_Akali_TrueDamage19"]),
            [.name("阿卡莉", .champion("DA_Akali_TrueDamage19"))]
        )
        XCTAssertEqual(
            names("阿卡莉（True Damage）"), [.name("阿卡莉（True Damage）", .champion("DA_Akali_TrueDamage19"))]
        )
    }

    func testThePiecesMakeUpTheText() {
        let text = "【重點】阿璃 > 悠咪。\n\n沒有名字的一行\n藍Buff"
        let joined = finder.pieces(in: text, of: Comp(name: "A")).map { piece -> String in
            switch piece {
            case .text(let text): return text
            case .name(let name, _): return name
            }
        }.joined()
        XCTAssertEqual(joined, text)
        XCTAssertEqual(finder.pieces(in: "", of: Comp(name: "A")), [])
    }
}
