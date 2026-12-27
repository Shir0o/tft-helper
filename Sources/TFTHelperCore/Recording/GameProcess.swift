import Foundation

/// Recognises Riot's games from what macOS reports about a running app.
/// Nothing here talks to a game, its launcher or any Riot service.
///
/// There are two:
/// - TFT, since patch 18.7 (November 2026) an app of its own on the Mac:
///   `/Applications/Teamfight Tactics.app`, bundle ID
///   `com.riotgames.league.teamfighttactics`. The lobby and the match are one
///   process, so `TFTMatchWatcher` finds out when a match is on.
/// - League of Legends, whose in-game client runs only during a match:
///   `…/Contents/LoL/Game/LeagueofLegends.app`, bundle ID
///   `com.riotgames.LeagueofLegends.GameClient`. Its lobby is
///   `…/Contents/LoL/LeagueClient.app` and `LeagueClientUx.app`.
///
/// Both come from public reports, not from a Mac with the games installed.
/// Either the ID or the path is enough, so one change by Riot doesn't break
/// detection.
public enum GameProcess {
    /// TFT's own app. Being open doesn't mean that a match is on.
    public static func isTFTClient(bundleID: String?, bundlePath: String?) -> Bool {
        let bundleID = bundleID?.lowercased() ?? ""
        let fileName = bundlePath?.lowercased().split(separator: "/").last.map(String.init) ?? ""
        if ["crash", "helper", "updater"].contains(where: { bundleID.contains($0) || fileName.contains($0) }) {
            return false
        }
        return bundleID.hasPrefix("com.riotgames.league.teamfighttactics")
            || fileName == "teamfight tactics.app"
    }

    /// League's in-game client. Runs only while a match is on.
    public static func isGameClient(bundleID: String?, bundlePath: String?, name: String?) -> Bool {
        let bundleID = bundleID?.lowercased() ?? ""
        let path = bundlePath?.lowercased() ?? ""
        let name = name?.lowercased() ?? ""
        let fileName = path.split(separator: "/").last.map(String.init) ?? ""

        // The outer "League of Legends.app" is part of every path, so only the
        // last path component may rule an app out.
        let excluded = ["leagueclient", "riotclient", "crash", "helper", "patcher", "updater"]
        let ownNames = [bundleID, fileName, name].map { $0.replacingOccurrences(of: " ", with: "") }
        if excluded.contains(where: { word in ownNames.contains { $0.contains(word) } }) {
            return false
        }

        if bundleID.hasPrefix("com.riotgames."), bundleID.hasSuffix(".gameclient") {
            return true
        }
        if path.contains("/contents/lol/game/") {
            return true
        }
        // The game without the expected folder. The launcher's own bundle has
        // spaces in its name ("League of Legends.app"), so it doesn't match.
        // A display name alone is never enough: the launcher shares it.
        return path.contains("/contents/lol/") && fileName == "leagueoflegends.app"
    }
}

/// The parts of an on-screen window that decide which one to record.
public struct CaptureWindow: Equatable, Sendable {
    public let id: UInt32
    public let processID: Int32
    public let title: String
    public let appName: String
    public let bundleID: String
    public let width: Double
    public let height: Double

    public init(
        id: UInt32,
        processID: Int32,
        title: String = "",
        appName: String = "",
        bundleID: String = "",
        width: Double,
        height: Double
    ) {
        self.id = id
        self.processID = processID
        self.title = title
        self.appName = appName
        self.bundleID = bundleID
        self.width = width
        self.height = height
    }

    private var area: Double { width * height }

    /// Same window with the same size as before.
    public func isUnchanged(from earlier: CaptureWindow?) -> Bool {
        guard let earlier else { return false }
        return id == earlier.id && width == earlier.width && height == earlier.height
    }

    /// The largest window that belongs to the game process. Small windows
    /// (splash screens, invisible helper windows) don't count.
    public static func gameWindow(in windows: [CaptureWindow], gameProcessIDs: Set<Int32>) -> CaptureWindow? {
        windows
            .filter { gameProcessIDs.contains($0.processID) && $0.width >= 400 && $0.height >= 300 }
            .max { $0.area < $1.area }
    }

    /// Name-based choice for a manual start when no game process was
    /// recognised. Goes by the owning app, never the title, so a browser tab
    /// about TFT is never recorded.
    public static func fallbackWindow(in windows: [CaptureWindow]) -> CaptureWindow? {
        func rank(_ window: CaptureWindow) -> Int? {
            guard window.width > 200, window.height > 150 else { return nil }
            func has(_ text: String, _ word: String) -> Bool {
                text.range(of: word, options: .caseInsensitive) != nil
            }
            let isRiotApp = has(window.bundleID, "com.riotgames")
                || has(window.appName, "League of Legends")
                || has(window.appName, "Teamfight Tactics")
            let isLobby = has(window.bundleID, "client") && !has(window.bundleID, "gameclient")
            guard isRiotApp else { return nil }
            return isLobby ? 1 : 0
        }
        return windows
            .compactMap { window in rank(window).map { (rank: $0, window: window) } }
            .min { lhs, rhs in
                lhs.rank != rhs.rank ? lhs.rank < rhs.rank : lhs.window.area > rhs.window.area
            }?
            .window
    }
}

/// Size of the recorded video.
public struct CaptureSize: Equatable, Sendable {
    public let width: Int
    public let height: Int

    /// Fits a window into `maxWidth` x `maxHeight` with its aspect ratio kept
    /// and never enlarged. Both sides are even, as 4:2:0 video requires.
    public static func fitting(
        pixelWidth: Double,
        pixelHeight: Double,
        maxWidth: Int = 1920,
        maxHeight: Int = 1080
    ) -> CaptureSize {
        guard pixelWidth.isFinite, pixelHeight.isFinite, pixelWidth >= 1, pixelHeight >= 1 else {
            return CaptureSize(width: maxWidth, height: maxHeight)
        }
        let scale = min(1, Double(maxWidth) / pixelWidth, Double(maxHeight) / pixelHeight)
        func even(_ value: Double, max limit: Int) -> Int {
            min(max(Int((value * scale / 2).rounded()) * 2, 2), limit)
        }
        return CaptureSize(width: even(pixelWidth, max: maxWidth), height: even(pixelHeight, max: maxHeight))
    }
}
