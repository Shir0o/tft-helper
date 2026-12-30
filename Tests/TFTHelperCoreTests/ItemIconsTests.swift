import XCTest
@testable import TFTHelperCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class ItemIconsTests: XCTestCase {
    private var directory: URL!
    private var icons: ItemIcons!

    private static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1])
    private static let list = Data("""
    {"type": "tft-item", "data": {
      "DA_BlueBuff": {"id": "DA_BlueBuff", "image": {"full": "DA_BlueBuff.png", "group": "tft-item"}},
      "path/to/bow": {"id": "DA_Component_RecurveBow", "image": {"full": "Bow_2.png", "group": "tft-item"}},
      "DA_Gone": {"id": "DA_Gone", "image": {"full": "DA_Gone.png", "group": "tft-item"}},
      "DA_NoImage": {"id": "DA_NoImage", "image": {"full": ""}},
      "DA_Elsewhere": {"id": "DA_Elsewhere", "image": {"full": "../../x.png", "group": "tft-item"}}
    }}
    """.utf8)
    private static let base = "https://ddragon.leagueoflegends.com/cdn/16.24.1/"
    private let wanted = ["DA_BlueBuff", "DA_Component_RecurveBow", "DA_Gone", "DA_NoImage", "DA_Elsewhere", "DA_Unlisted"]

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("icons-\(UUID().uuidString)")
        icons = ItemIcons(patch: "16.24.1", directoryURL: directory)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private static func answer(_ request: URLRequest) -> HTTPResponse {
        let url = request.url?.absoluteString ?? ""
        if url.hasSuffix("tft-item.json") { return HTTPResponse(status: 200, body: list) }
        return url.contains("DA_Gone") ? HTTPResponse(status: 403) : HTTPResponse(status: 200, body: png)
    }

    private func exists(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: icons.fileURL(for: id).path)
    }

    func testDownloadsEachIconOnce() async throws {
        let transport = FakeTransport { Self.answer($0) }
        try await icons.download(wanted, transport: transport, mayRequest: { true }, saved: {})
        XCTAssertEqual(transport.urls, [
            Self.base + "data/en_US/tft-item.json",
            Self.base + "img/tft-item/DA_BlueBuff.png",
            Self.base + "img/tft-item/Bow_2.png",
            Self.base + "img/tft-item/DA_Gone.png"
        ])
        XCTAssertTrue(transport.requests.allSatisfy { ($0.allHTTPHeaderFields ?? [:]).isEmpty && $0.httpBody == nil })
        XCTAssertEqual(wanted.filter(exists), ["DA_BlueBuff", "DA_Component_RecurveBow"])
        XCTAssertTrue(icons.isComplete)
        try await icons.download(wanted, transport: transport, mayRequest: { true }, saved: {})
        XCTAssertEqual(transport.requests.count, 4, "Nothing is asked again")
    }

    func testAsksNothingDuringAGame() async {
        let transport = FakeTransport { Self.answer($0) }
        do {
            try await icons.download(wanted, transport: transport, mayRequest: { false }, saved: {})
            XCTFail("Must stop")
        } catch {}
        XCTAssertEqual(transport.urls, [])
        XCTAssertFalse(icons.isComplete)
    }

    func testGoesOnAfterAnError() async throws {
        let transport = FakeTransport { request in
            if request.url?.absoluteString.contains("Bow_2") == true { return HTTPResponse(status: 503) }
            return Self.answer(request)
        }
        do {
            try await icons.download(wanted, transport: transport, mayRequest: { true }, saved: {})
            XCTFail("Must stop")
        } catch {}
        XCTAssertTrue(exists("DA_BlueBuff"))
        XCTAssertFalse(icons.isComplete)
        transport.setAnswer { Self.answer($0) }
        try await icons.download(wanted, transport: transport, mayRequest: { true }, saved: {})
        XCTAssertTrue(exists("DA_Component_RecurveBow"))
        XCTAssertEqual(transport.urls.filter { $0.contains("DA_BlueBuff") }.count, 1)
        XCTAssertTrue(icons.isComplete)
    }

    func testKeepsOnlyPictures() async throws {
        let transport = FakeTransport { request in
            let answer = Self.answer(request)
            return answer.body == Self.png ? HTTPResponse(status: 200, body: Data("<html>".utf8)) : answer
        }
        try await icons.download(wanted, transport: transport, mayRequest: { true }, saved: {})
        XCTAssertEqual(wanted.filter(exists), [])
    }
}
