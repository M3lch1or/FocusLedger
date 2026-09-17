import Foundation

public struct AreaSummary: Identifiable, Equatable, Sendable {
    public var id: String { "\(areaID.uuidString)-\(areaName)" }
    public let areaID: UUID
    public let areaName: String
    public let colorHex: String
    public let focusedSeconds: TimeInterval

    public init(areaID: UUID, areaName: String, colorHex: String, focusedSeconds: TimeInterval) {
        self.areaID = areaID
        self.areaName = areaName
        self.colorHex = colorHex
        self.focusedSeconds = focusedSeconds
    }
}

public enum FocusStatistics {
    public static func sessions(
        on day: Date,
        from sessions: [FocusSession],
        calendar: Calendar = .current
    ) -> [FocusSession] {
        sessions
            .filter { calendar.isDate($0.startedAt, inSameDayAs: day) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    public static func summaries(
        on day: Date,
        from sessions: [FocusSession],
        calendar: Calendar = .current
    ) -> [AreaSummary] {
        let daily = self.sessions(on: day, from: sessions, calendar: calendar)
        let grouped = Dictionary(grouping: daily) { session in
            SummaryKey(
                areaID: session.areaID,
                areaName: session.areaName,
                colorHex: session.areaColorHex
            )
        }

        return grouped.map { key, values in
            AreaSummary(
                areaID: key.areaID,
                areaName: key.areaName,
                colorHex: key.colorHex,
                focusedSeconds: values.reduce(0) { $0 + $1.focusedSeconds }
            )
        }
        .sorted { $0.focusedSeconds > $1.focusedSeconds }
    }

    public static func total(
        on day: Date,
        from sessions: [FocusSession],
        calendar: Calendar = .current
    ) -> TimeInterval {
        self.sessions(on: day, from: sessions, calendar: calendar)
            .reduce(0) { $0 + $1.focusedSeconds }
    }

    private struct SummaryKey: Hashable {
        let areaID: UUID
        let areaName: String
        let colorHex: String
    }
}

public enum DurationText {
    public static func timer(_ seconds: TimeInterval) -> String {
        let wholeSeconds = max(0, Int(ceil(seconds)))
        let hours = wholeSeconds / 3600
        let minutes = (wholeSeconds % 3600) / 60
        let remainder = wholeSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%02d:%02d", minutes, remainder)
    }

    public static func readable(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(0, Int(seconds.rounded() / 60))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0, minutes > 0 { return "\(hours) 小时 \(minutes) 分钟" }
        if hours > 0 { return "\(hours) 小时" }
        if totalMinutes > 0 { return "\(totalMinutes) 分钟" }
        return "不足 1 分钟"
    }
}
