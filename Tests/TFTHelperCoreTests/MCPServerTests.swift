import XCTest
@testable import TFTHelperCore

final class MCPServerTests: XCTestCase {
    private var directory: URL!
    private var store: CompStore!
    private var server: MCPServer!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mcp-\(UUID().uuidString)")
        store = CompStore(directoryURL: directory)
        server = MCPServer(store: store, catalog: try CompCatalog.loadBundled(), version: "1.2.3")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func send(_ line: String) throws -> JSONValue {
        let answer = try XCTUnwrap(server.respond(to: line))
        XCTAssertFalse(answer.contains("\n"), "One message is one line")
        return try JSONDecoder().decode(JSONValue.self, from: Data(answer.utf8))
    }

    private func call(_ tool: String, _ arguments: String) throws -> (text: String, isError: Bool) {
        let answer = try send(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"\#(tool)","arguments":\#(arguments)}}"#)
        let result = try XCTUnwrap(answer["result"])
        guard case .array(let content)? = result["content"] else { throw XCTSkip("No content") }
        return (content.first?["text"]?.string ?? "", result["isError"] == true)
    }

    // MARK: - Protocol

    func testInitializeAgreesOnAVersion() throws {
        let answer = try send(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}}}"#)
        XCTAssertEqual(answer["id"], 0)
        XCTAssertEqual(answer["result"]?["protocolVersion"], "2025-06-18")
        XCTAssertEqual(answer["result"]?["serverInfo"]?["version"], "1.2.3")
        XCTAssertEqual(answer["result"]?["capabilities"], ["tools": [:]])
        let unknown = try send(#"{"jsonrpc":"2.0","id":"a","method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#)
        XCTAssertEqual(unknown["id"], "a")
        XCTAssertEqual(unknown["result"]?["protocolVersion"], "2025-11-25")
    }

    func testDiscoverAndPerRequestVersions() throws {
        func meta(_ version: String) -> String { #"{"_meta":{"io.modelcontextprotocol/protocolVersion":"\#(version)"}}"# }
        let found = try send(#"{"jsonrpc":"2.0","id":1,"method":"server/discover","params":\#(meta("2026-07-28"))}"#)
        XCTAssertEqual(found["result"]?["supportedVersions"], ["2026-07-28"])
        XCTAssertEqual(found["result"]?["resultType"], "complete")
        let tools = try send(#"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":\#(meta("2026-07-28"))}"#)
        XCTAssertEqual(tools["result"]?["cacheScope"], "public")
        let old = try send(#"{"jsonrpc":"2.0","id":3,"method":"tools/list","params":\#(meta("1900-01-01"))}"#)
        XCTAssertEqual(old["error"]?["code"], -32022)
        XCTAssertEqual(old["error"]?["data"]?["supported"], ["2026-07-28"])
    }

    func testListsTheTools() throws {
        let answer = try send(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)
        guard case .array(let tools)? = answer["result"]?["tools"] else { return XCTFail("No tools") }
        XCTAssertEqual(tools.compactMap { $0["name"]?.string }, ["save_comp", "list_comps", "get_comp", "list_names"])
        XCTAssertTrue(tools.allSatisfy { $0["inputSchema"]?["type"] == "object" })
        XCTAssertNil(answer["result"]?["resultType"], "Only for clients that send a version")
    }

    func testOddMessages() throws {
        XCTAssertNil(server.respond(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#))
        XCTAssertNil(server.respond(to: "  "))
        XCTAssertNil(server.respond(to: #"{"jsonrpc":"2.0","id":1,"result":{}}"#))
        XCTAssertEqual(try send("{")["error"]?["code"], -32700)
        XCTAssertEqual(try send("[]")["error"]?["code"], -32600)
        XCTAssertEqual(try send(#"{"jsonrpc":"2.0","id":1,"method":"resources/list"}"#)["error"]?["code"], -32601)
        XCTAssertEqual(try send(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"x"}}"#)["error"]?["code"], -32602)
        XCTAssertEqual(try send(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#)["result"], [:])
    }

    // MARK: - Tools

    private let sample = """
    {"name": "海灘流行樂", "units": [
      {"champion": "Zac", "row": 1, "column": 4, "stars": 2, "items": ["Warmog's Armor"]},
      {"champion": "柔依", "row": 4, "column": 1, "stars": 3, "items": ["藍Buff", "Jeweled Gauntlet"]},
      {"champion": "Taric"}
    ], "item_priority": [{"item": "Blue Buff", "champion": "Zoe"}, {"item": "女神之淚"}],
    "component_priority": [{"component": "女神之淚", "count": 3}, "B.F. Sword"],
    "alternative_items": [{"item": "饕餮之卷", "champion": "Zoe", "when": " 衝 11 級 "}, {"item": "Mittens"}],
    "early_units": [{"champion": "Annie", "items": ["Blue Buff"]}, {"champion": "Taric"}],
    "late_units": [{"level": 9, "champion": "Smeech", "replaces": "Taric", "items": ["Titan's Resolve"]}],
    "flex_units": [{"champion": "Ziggs", "replaces": "Zoe"}, {"champion": "Sona", "replaces": "Smeech", "note": "10 級"}],
    "augments": ["Pandora's Bench", " 獨行俠 ", ""], "augment_types": ["combat", "裝備", "emblem"],
    "notes": " 合作每場不同 ", "patch": "16.24", "unsure": ["塔里克的位置", " "]}
    """

    func testSavesWhatClaudeRead() throws {
        let answer = try call("save_comp", sample)
        XCTAssertFalse(answer.isError, answer.text)
        let comp = try XCTUnwrap(store.list().first)
        XCTAssertTrue(answer.text.contains(comp.id.uuidString))
        XCTAssertTrue(answer.text.contains("No position: Taric"))
        XCTAssertEqual(comp.name, "海灘流行樂")
        XCTAssertEqual(comp.units.map(\.championId), ["DA_Zac19", "DA_Zoe19", "DA_Taric19"])
        XCTAssertEqual(comp.units.map(\.position), [HexPosition(row: 0, col: 3), HexPosition(row: 3, col: 0), nil])
        XCTAssertEqual(comp.units[1].items, ["DA_BlueBuff", "DA_JeweledGauntlet"])
        XCTAssertEqual(comp.units[1].stars, 3)
        XCTAssertEqual(comp.itemPriority.map(\.itemId), ["DA_BlueBuff", "DA_Component_TearOfTheGoddess"])
        XCTAssertEqual(comp.itemPriority.map(\.championId), ["DA_Zoe19", nil])
        XCTAssertEqual(
            comp.componentPriority.map(\.itemId), ["DA_Component_TearOfTheGoddess", "DA_Component_BFSword"]
        )
        XCTAssertEqual(comp.componentPriority.map(\.count), [3, nil])
        XCTAssertTrue(answer.text.contains("Components: Tear Of The Goddess x3 > BF Sword"))
        XCTAssertEqual(comp.altItems.map(\.itemId), ["DA_Heavenscale19_DangerousItem", "DA_Artifact_Mittens"])
        XCTAssertEqual(comp.altItems.map(\.championId), ["DA_Zoe19", nil])
        XCTAssertEqual(comp.altItems.map(\.when), ["衝 11 級", ""])
        XCTAssertEqual(comp.earlyUnits.map(\.championId), ["DA_Annie19", "DA_Taric19"])
        XCTAssertEqual(comp.earlyUnits.map(\.items), [["DA_BlueBuff"], []])
        XCTAssertEqual(comp.lateUnits.map(\.level), [9])
        XCTAssertEqual(comp.lateUnits.map(\.replaces), ["DA_Taric19"])
        XCTAssertEqual(comp.flexUnits.map(\.replaces), ["DA_Zoe19", "DA_Smeech19"])
        XCTAssertEqual(comp.flexUnits.map(\.note), ["", "10 級"])
        XCTAssertTrue(answer.text.contains("Level 9: Smeech for Taric, with Titans Resolve"))
        XCTAssertEqual(comp.augments.map(\.name), ["Pandora's Bench", "獨行俠"])
        XCTAssertEqual(comp.augmentTypes, [.combat, .items, .emblem])
        XCTAssertTrue(answer.text.contains("Augment types: combat > items > emblem"))
        XCTAssertEqual(comp.notes, "合作每場不同")
        XCTAssertEqual(comp.patch, "16.24")
        XCTAssertEqual(comp.unsure, ["塔里克的位置"])
    }

    func testReplacingKeepsTheCompItself() throws {
        _ = try call("save_comp", sample)
        let old = try XCTUnwrap(store.list().first)
        let answer = try call(
            "save_comp", #"{"id": "\#(old.id.uuidString)", "name": "B", "units": [{"champion": "Zoe"}]}"#
        )
        XCTAssertFalse(answer.isError, answer.text)
        XCTAssertEqual(store.list().map(\.name), ["B"])
        XCTAssertEqual(store.list().first?.createdAt, old.createdAt)
    }

    func testReadingACompGivesWhatSavingTakes() throws {
        _ = try call("save_comp", sample)
        let comp = try XCTUnwrap(store.list().first)
        XCTAssertTrue(try call("list_comps", "{}").text.contains(comp.id.uuidString))
        let text = try call("get_comp", #"{"id": "\#(comp.id.uuidString)"}"#).text
        XCTAssertFalse(try call("save_comp", text).isError)
        // Reading it again gives the same, so nothing is lost on the way.
        XCTAssertEqual(try call("get_comp", #"{"id": "\#(comp.id.uuidString)"}"#).text, text)
        let again = try XCTUnwrap(store.list().first)
        XCTAssertEqual(store.list().count, 1)
        XCTAssertEqual(again.units.map(\.championId), comp.units.map(\.championId))
        XCTAssertEqual(again.units.map(\.items), comp.units.map(\.items))
        XCTAssertEqual(again.units.map(\.position), comp.units.map(\.position))
        XCTAssertEqual(again.itemPriority.map(\.itemId), comp.itemPriority.map(\.itemId))
        XCTAssertEqual(again.componentPriority.map(\.itemId), comp.componentPriority.map(\.itemId))
        XCTAssertEqual(again.augments.map(\.name), comp.augments.map(\.name))
        XCTAssertEqual(again.augmentTypes, comp.augmentTypes)
    }

    func testMistakesSaveNothingAndSayWhatToFix() throws {
        let answer = try call("save_comp", """
        {"name": " ", "units": [
          {"champion": "Mordekaizer"},
          {"champion": "Akali"},
          {"champion": "Zoe", "row": 5, "column": 1},
          {"champion": "Zac", "row": 1, "column": 1},
          {"champion": "Taric", "row": 1, "column": 1},
          {"champion": "Leona", "row": 1},
          {"champion": "Viego", "stars": 4, "items": ["Infinity Edgy"]}
        ], "item_priority": [{"item": "Blue Buff", "champion": "Ahri"}],
        "alternative_items": [{"item": "Red Buff", "champion": "Ahri"}],
        "late_units": [{"champion": "Smeech"}, {"level": 9, "champion": "Smeech", "items": ["Red Buff", "Red Buff", "Red Buff", "Red Buff"]}],
        "flex_units": [{"champion": "Nobody"}, {"champion": "Ziggs", "replaces": "Ahri"}],
        "component_priority": ["Blue Buff", "反曲弓", "Recurve Bow"],
        "augment_types": ["econ", "gold", "econ"]}
        """)
        XCTAssertTrue(answer.isError)
        XCTAssertEqual(store.list(), [])
        for expected in [
            "name:", "Closest: Mordekaiser", "Akali (K/DA)", "row must be 1 to 4", "already taken by 札克",
            "both row and column", "stars must be", "Infinity Edge", "Ahri is not in units",
            "alternative_items[0] (Red Buff): Ahri is not in units", "late_units[0] (Smeech): give the level",
            "late_units[1] (Smeech): a champion holds at most 3", "flex_units[0] (Nobody)", "flex_units[1] (Ziggs): Ahri",
            "component_priority[0] (Blue Buff): not a component", "component_priority[2] (Recurve Bow): list each",
            "augment_types[1] (gold): use econ, items, combat, emblem", "augment_types[2] (econ): list each type once"
        ] {
            XCTAssertTrue(answer.text.contains(expected), "\(expected) is missing from:\n\(answer.text)")
        }
    }

    func testUnknownIDsAndArguments() throws {
        XCTAssertTrue(try call("get_comp", #"{"id": "x"}"#).isError)
        XCTAssertTrue(try call("save_comp", #"{"id": "x", "name": "A", "units": [{"champion": "Zoe"}]}"#).isError)
        XCTAssertTrue(try call("save_comp", #"{"name": "A"}"#).isError)
        XCTAssertTrue(try call("list_names", "{}").isError)
        let champions = try call("list_names", #"{"kind": "champions"}"#).text
        XCTAssertTrue(champions.contains("Zoe / 柔依 (1 cost)"))
        XCTAssertTrue(champions.contains("Infernal Idol / 煉獄偶像 (from Rock)"))
        XCTAssertTrue(try call("list_names", #"{"kind": "items"}"#).text.contains("Infinity Edge / 無盡之刃"))
        XCTAssertEqual(try call("list_comps", "{}").text, "No comps are saved yet.")
    }

    // MARK: - Connecting Claude

    func testExtensionStartsTheInstalledApp() throws {
        let path = "/Applications/Someone's Apps/TFTHelper"
        let files = try ClaudeExtension.files(executablePath: path, version: "1.2.3")
        let script = String(decoding: try XCTUnwrap(files["server/start.sh"]), as: UTF8.self)
        XCTAssertEqual(script, "#!/bin/sh\nexec '/Applications/Someone'\\''s Apps/TFTHelper' --mcp\n")
        let manifest = try JSONDecoder().decode(JSONValue.self, from: try XCTUnwrap(files["manifest.json"]))
        XCTAssertEqual(manifest["server"]?["mcp_config"]?["args"], ["${__dirname}/server/start.sh"])
        XCTAssertEqual(
            ClaudeExtension.terminalCommand(executablePath: "/A/B"),
            "claude mcp add --scope user tft-helper -- '/A/B' --mcp"
        )
    }
}
