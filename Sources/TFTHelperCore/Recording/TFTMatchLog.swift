import Darwin
import Foundation

/// What the standalone TFT client is doing, as far as its log shows.
public enum TFTMatchState: Equatable, Sendable {
    /// No log from this run of the client, or nothing useful in it yet.
    case unknown
    case lobby
    /// The number tells one match from the next.
    case match(Int)
}

/// Finds the lines in TFT's log that say a match was joined or left.
///
/// The standalone client is one process with one window for both the lobby and
/// the match, so macOS alone can't tell when a match starts. The client's log
/// can: Unreal Engine writes a line each time it opens a map.
///
///     …Browse Started Browse: "203.0.113.5:7000/Mode_Bootstrap/…"    joined a game server
///     …Browse Started Browse: "/Mode_Bootstrap/Bootstrap?closed"     back to a local map
///
/// Only the character after the quote is looked at. Nothing is kept from the
/// log, which also holds account details.
///
/// The format was checked against the notes and code of Rekko
/// (https://github.com/ash1day/rekko), which records TFT on macOS this way.
struct TFTMatchLogParser: Sendable {
    private static let marker = Data("Browse Started Browse: \"".utf8)

    /// Nil until the first of these lines.
    private(set) var isInMatch: Bool?
    private(set) var matchesJoined = 0
    /// The end of the last chunk, in case a marker was cut in two. One byte too
    /// short to hold a marker and the character after it, so no line is
    /// counted twice.
    private var tail = Data()

    /// For a new log. The count goes on, so match numbers stay unique.
    mutating func startNewLog() {
        isInMatch = nil
        tail = Data()
    }

    mutating func consume(_ chunk: Data) {
        let text = tail + chunk
        var position = text.startIndex
        while let found = text.range(of: Self.marker, in: position..<text.endIndex),
              found.upperBound < text.endIndex {
            opened(mapStartingWith: text[found.upperBound])
            position = found.upperBound
        }
        tail = Data(text.suffix(Self.marker.count))
    }

    private mutating func opened(mapStartingWith character: UInt8) {
        switch character {
        case UInt8(ascii: "/"):
            isInMatch = false
        case UInt8(ascii: "\""):
            break
        default:
            // Joining again without leaving is still the same match.
            if isInMatch != true { matchesJoined += 1 }
            isInMatch = true
        }
    }
}

/// Reads what TFT has added to its log since the last time. Read-only.
public struct TFTMatchLogReader: Sendable {
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/TFT/TFT.log")
    }

    private static let chunkSize = 1 << 20

    private let url: URL
    private var fileNumber: UInt64?
    private var offset: UInt64 = 0
    private var parser = TFTMatchLogParser()

    public init(url: URL = TFTMatchLogReader.defaultURL) {
        self.url = url
    }

    /// `clientStartedAt` is when the running client was launched. A log last
    /// written before that belongs to an earlier run, which may have ended in
    /// the middle of a match.
    public mutating func poll(clientStartedAt: Date?) -> TFTMatchState {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .unknown }
        defer { try? handle.close() }
        // Asks the open file, not the path: TFT may move the log in between.
        var info = stat()
        guard fstat(handle.fileDescriptor, &info) == 0 else { return .unknown }
        if let clientStartedAt {
            let modified = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
            guard modified >= clientStartedAt.timeIntervalSince1970 - 1 else { return .unknown }
        }

        // TFT moves the old log away and makes a new one on every launch.
        let number = UInt64(info.st_ino)
        if number != fileNumber || UInt64(max(0, info.st_size)) < offset {
            fileNumber = number
            offset = 0
            parser.startNewLog()
        }
        do {
            try handle.seek(toOffset: offset)
            while let chunk = try handle.read(upToCount: Self.chunkSize), !chunk.isEmpty {
                parser.consume(chunk)
                offset += UInt64(chunk.count)
            }
        } catch {
            return .unknown
        }
        switch parser.isInMatch {
        case nil: return .unknown
        case false?: return .lobby
        case true?: return .match(parser.matchesJoined)
        }
    }
}

public enum ProcessStart {
    /// When a process was launched, from the kernel. `NSRunningApplication`
    /// has no launch date for apps that another process started, and the Riot
    /// Client starts TFT.
    public static func date(of processID: Int32) -> Date? {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, processID]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let started = info.kp_proc.p_un.__p_starttime
        guard started.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(started.tv_sec) + Double(started.tv_usec) / 1e6)
    }
}
