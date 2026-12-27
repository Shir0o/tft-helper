import XCTest
@testable import TFTHelperCore

final class GameProcessTests: XCTestCase {
    private let root = "/Applications/League of Legends.app/Contents/LoL"

    func testGameClientIsRecognised() {
        XCTAssertTrue(GameProcess.isGameClient(
            bundleID: "com.riotgames.LeagueofLegends.GameClient",
            bundlePath: "\(root)/Game/LeagueofLegends.app",
            name: "League of Legends"
        ))
        // Either the ID or the path is enough.
        XCTAssertTrue(GameProcess.isGameClient(
            bundleID: "com.riotgames.LeagueofLegends.GameClient", bundlePath: nil, name: nil
        ))
        XCTAssertTrue(GameProcess.isGameClient(
            bundleID: nil, bundlePath: "\(root)/Game/LeagueofLegends.app", name: nil
        ))
        XCTAssertTrue(GameProcess.isGameClient(
            bundleID: nil, bundlePath: "/Users/me/Games/League of Legends.app/Contents/LOL/Game/LeagueofLegends.app/", name: nil
        ))
        XCTAssertTrue(GameProcess.isGameClient(
            bundleID: nil,
            bundlePath: "\(root)/RADS/solutions/lol_game_client_sln/releases/0.0.0.1/deploy/LeagueofLegends.app",
            name: nil
        ))
    }

    func testLobbyAndLauncherAreNotTheGame() {
        let others: [(String?, String?, String?)] = [
            ("com.riotgames.LeagueofLegends.LeagueClient", "\(root)/LeagueClient.app", "League of Legends"),
            ("com.riotgames.LeagueofLegends.LeagueClientUx", "\(root)/LeagueClientUx.app", "League of Legends"),
            (nil, "\(root)/LeagueClient.app/Contents/Frameworks/LeagueClientUx Helper (GPU).app", "LeagueClientUx Helper"),
            ("com.riotgames.leagueoflegends", "/Applications/League of Legends.app", "League of Legends"),
            ("com.riotgames.RiotGames.RiotClient", "/Users/Shared/Riot Games/Riot Client.app", "Riot Client"),
            (nil, "\(root)/Game/LeagueCrashHandler.app", "LeagueCrashHandler"),
            (nil, nil, "League of Legends"),
            ("com.shir0o.tft-helper", "/Applications/TFTHelper.app", "TFT Helper"),
            ("com.apple.Safari", "/Applications/Safari.app", "Safari"),
            (nil, nil, nil)
        ]
        for (bundleID, path, name) in others {
            XCTAssertFalse(
                GameProcess.isGameClient(bundleID: bundleID, bundlePath: path, name: name),
                "\(bundleID ?? "-") \(path ?? "-") \(name ?? "-")"
            )
        }
    }

    func testTFTsOwnAppIsRecognised() {
        let path = "/Applications/Teamfight Tactics.app"
        let id = "com.riotgames.league.teamfighttactics"
        XCTAssertTrue(GameProcess.isTFTClient(bundleID: id, bundlePath: path))
        XCTAssertTrue(GameProcess.isTFTClient(bundleID: id, bundlePath: nil))
        XCTAssertTrue(GameProcess.isTFTClient(bundleID: nil, bundlePath: "/Volumes/Games/Teamfight Tactics.app/"))
        // Being open is not enough to count as a game that is on.
        XCTAssertFalse(GameProcess.isGameClient(bundleID: id, bundlePath: path, name: "Teamfight Tactics"))
    }

    func testOtherAppsAreNotTFT() {
        let others: [(String?, String?)] = [
            ("com.riotgames.RiotGames.RiotClient", "/Users/Shared/Riot Games/Riot Client.app"),
            ("com.riotgames.LeagueofLegends.GameClient", "\(root)/Game/LeagueofLegends.app"),
            ("com.epicgames.CrashReportClient", "/Applications/Teamfight Tactics.app/Contents/UE/CrashReportClient.app"),
            ("com.shir0o.tft-helper", "/Applications/TFTHelper.app"),
            (nil, nil)
        ]
        for (bundleID, path) in others {
            XCTAssertFalse(GameProcess.isTFTClient(bundleID: bundleID, bundlePath: path), "\(bundleID ?? "-")")
        }
    }

    func testGameWindowIsLargestOfTheGameProcess() {
        let windows = [
            CaptureWindow(id: 1, processID: 10, title: "League of Legends", width: 3000, height: 2000),
            CaptureWindow(id: 2, processID: 20, width: 100, height: 100),
            CaptureWindow(id: 3, processID: 20, width: 800, height: 600),
            CaptureWindow(id: 4, processID: 20, width: 1280, height: 800)
        ]
        XCTAssertEqual(CaptureWindow.gameWindow(in: windows, gameProcessIDs: [20])?.id, 4)
        XCTAssertNil(CaptureWindow.gameWindow(in: Array(windows.prefix(2)), gameProcessIDs: [20]))
        XCTAssertNil(CaptureWindow.gameWindow(in: windows, gameProcessIDs: []))
    }

    func testFallbackPrefersTheGameAndIgnoresBrowserTabs() {
        let browser = CaptureWindow(
            id: 1, processID: 1, title: "Teamfight Tactics guide", appName: "Safari",
            bundleID: "com.apple.Safari", width: 2000, height: 1400
        )
        let lobby = CaptureWindow(
            id: 2, processID: 2, title: "League of Legends", appName: "League of Legends",
            bundleID: "com.riotgames.LeagueofLegends.LeagueClientUx", width: 1600, height: 900
        )
        let game = CaptureWindow(
            id: 3, processID: 3, title: "League of Legends (TM) Client", appName: "League Of Legends",
            bundleID: "com.riotgames.LeagueofLegends.GameClient", width: 1024, height: 768
        )
        let unrelated = CaptureWindow(id: 4, processID: 4, title: "Notes", appName: "Notes", width: 900, height: 900)
        XCTAssertEqual(CaptureWindow.fallbackWindow(in: [unrelated, browser, lobby, game])?.id, 3)
        XCTAssertEqual(CaptureWindow.fallbackWindow(in: [unrelated, browser, lobby])?.id, 2)
        XCTAssertNil(CaptureWindow.fallbackWindow(in: [unrelated, browser]))

        let riotClient = CaptureWindow(
            id: 5, processID: 5, title: "Riot Client", appName: "Riot Client",
            bundleID: "com.riotgames.RiotGames.RiotClient", width: 1600, height: 900
        )
        let tft = CaptureWindow(
            id: 6, processID: 6, title: "Teamfight Tactics", appName: "Teamfight Tactics",
            bundleID: "com.riotgames.league.teamfighttactics", width: 1280, height: 720
        )
        XCTAssertEqual(CaptureWindow.fallbackWindow(in: [riotClient, browser, tft])?.id, 6)
    }

    func testWindowIsUnchangedOnlyWithSameSize() {
        let window = CaptureWindow(id: 1, processID: 1, width: 1280, height: 720)
        XCTAssertFalse(window.isUnchanged(from: nil))
        XCTAssertTrue(window.isUnchanged(from: window))
        XCTAssertFalse(window.isUnchanged(from: CaptureWindow(id: 1, processID: 1, width: 1920, height: 1080)))
        XCTAssertFalse(window.isUnchanged(from: CaptureWindow(id: 2, processID: 1, width: 1280, height: 720)))
    }

    func testCaptureSizeKeepsAspectRatioAndIsEven() {
        func size(_ width: Double, _ height: Double) -> CaptureSize {
            CaptureSize.fitting(pixelWidth: width, pixelHeight: height)
        }
        XCTAssertEqual(size(3840, 2160), CaptureSize(width: 1920, height: 1080))
        XCTAssertEqual(size(2880, 1800), CaptureSize(width: 1728, height: 1080))
        XCTAssertEqual(size(1280, 720), CaptureSize(width: 1280, height: 720), "never enlarged")
        XCTAssertEqual(size(5120, 1440), CaptureSize(width: 1920, height: 540))
        XCTAssertEqual(size(0, 0), CaptureSize(width: 1920, height: 1080))
        for width in stride(from: 401.0, through: 4001, by: 77) {
            let result = size(width, 1235)
            XCTAssertEqual(result.width % 2, 0)
            XCTAssertEqual(result.height % 2, 0)
            XCTAssertLessThanOrEqual(result.width, 1920)
            XCTAssertLessThanOrEqual(result.height, 1080)
            XCTAssertEqual(Double(result.width) / Double(result.height), width / 1235, accuracy: 0.01)
        }
    }
}
