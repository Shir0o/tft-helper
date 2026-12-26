import Foundation

/// Traditional Chinese display strings shared by the views.
enum Formatting {
    static let locale = Locale(identifier: "zh_TW")

    /// "12:34", or "1:02:34" once the recording passes an hour.
    static func clock(_ totalSeconds: Int) -> String {
        let seconds = max(0, totalSeconds)
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let rest = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%02d:%02d", minutes, rest)
    }

    /// "12 分 34 秒", for screen readers.
    static func spokenDuration(_ totalSeconds: Int) -> String {
        let seconds = max(0, totalSeconds)
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours) 小時") }
        if hours > 0 || minutes > 0 { parts.append("\(minutes) 分") }
        parts.append("\(seconds % 60) 秒")
        return parts.joined(separator: " ")
    }

    /// "32 分鐘", "1 小時 5 分鐘" or "45 秒", for the recordings list.
    static func duration(_ duration: Double) -> String {
        guard duration.isFinite else { return "0 秒" }
        let seconds = max(0, Int(duration))
        if seconds < 60 { return "\(seconds) 秒" }
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        if hours == 0 { return "\(minutes) 分鐘" }
        return minutes == 0 ? "\(hours) 小時" : "\(hours) 小時 \(minutes) 分鐘"
    }

    static func placement(_ placement: Int?) -> String {
        guard let placement else { return "未設定" }
        return "第 \(placement) 名"
    }
}
