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

/// One hour of a ledger day and the focus time that started within it.
public struct HourBucket: Identifiable, Equatable, Sendable {
    /// The bucket's start moment, anchored inside the day's window.
    public let startsAt: Date
    /// The wall-clock hour `startsAt` falls on, `0...23`.
    public let clockHour: Int
    public let focusedSeconds: TimeInterval
    public var id: Int { clockHour }

    public init(startsAt: Date, clockHour: Int, focusedSeconds: TimeInterval) {
        self.startsAt = startsAt
        self.clockHour = clockHour
        self.focusedSeconds = focusedSeconds
    }
}

public enum FocusStatistics {
    /// The day a moment is accounted to, normalized to that day's midnight.
    ///
    /// A moment before the boundary hour is accounted to the previous day, so at
    /// a 05:00 boundary anything up to 04:59:59 belongs to the prior date.
    public static func ledgerDay(
        of moment: Date,
        dayStartHour: Int,
        calendar: Calendar = .current
    ) -> Date {
        let shifted = calendar.date(
            byAdding: .hour,
            value: -dayStartHour,
            to: moment
        ) ?? moment
        return calendar.startOfDay(for: shifted)
    }

    /// The absolute interval covered by a day label, as `[start, end)`.
    ///
    /// `day` is the label rather than a moment: any date whose midnight identifies
    /// the day works, which is what a `DatePicker` hands back. With a 05:00
    /// boundary the label `2023-11-14` covers `2023-11-14 05:00 ..< 2023-11-15 05:00`.
    public static func interval(
        ofLedgerDay day: Date,
        dayStartHour: Int,
        calendar: Calendar = .current
    ) -> DateInterval {
        let midnight = calendar.startOfDay(for: day)
        let start = calendar.date(
            byAdding: .hour,
            value: dayStartHour,
            to: midnight
        ) ?? midnight
        let end = calendar.date(byAdding: .day, value: 1, to: start)
            ?? start.addingTimeInterval(86_400)
        return DateInterval(start: start, end: end)
    }

    public static func sessions(
        on day: Date,
        from sessions: [FocusSession],
        dayStartHour: Int,
        calendar: Calendar = .current
    ) -> [FocusSession] {
        let window = interval(ofLedgerDay: day, dayStartHour: dayStartHour, calendar: calendar)
        return sessions
            .filter { session in
                session.startedAt >= window.start && session.startedAt < window.end
            }
            .sorted { $0.startedAt > $1.startedAt }
    }

    public static func summaries(
        on day: Date,
        from sessions: [FocusSession],
        dayStartHour: Int,
        calendar: Calendar = .current
    ) -> [AreaSummary] {
        let daily = self.sessions(
            on: day,
            from: sessions,
            dayStartHour: dayStartHour,
            calendar: calendar
        )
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
        dayStartHour: Int,
        calendar: Calendar = .current
    ) -> TimeInterval {
        self.sessions(
            on: day,
            from: sessions,
            dayStartHour: dayStartHour,
            calendar: calendar
        )
        .reduce(0) { $0 + $1.focusedSeconds }
    }

    /// Total focus time per ledger day across the whole history, keyed by the
    /// day label (its midnight). Sessions past midnight fold into the day they
    /// belong to under the boundary, just like the per-day statistics.
    public static func dailyTotals(
        from sessions: [FocusSession],
        dayStartHour: Int,
        calendar: Calendar = .current
    ) -> [Date: TimeInterval] {
        var totals: [Date: TimeInterval] = [:]
        for session in sessions {
            let day = ledgerDay(
                of: session.startedAt,
                dayStartHour: dayStartHour,
                calendar: calendar
            )
            totals[day, default: 0] += session.focusedSeconds
        }
        return totals
    }

    /// Focus totals per hour across a ledger day, ordered from the boundary
    /// hour so the series reads chronologically through the day. A session
    /// lands in the bucket of the wall-clock hour it started in, matching how
    /// the ledger day itself is assigned.
    public static func hourlyTotals(
        on day: Date,
        from sessions: [FocusSession],
        dayStartHour: Int,
        calendar: Calendar = .current
    ) -> [HourBucket] {
        let window = interval(ofLedgerDay: day, dayStartHour: dayStartHour, calendar: calendar)
        var totals: [Int: TimeInterval] = [:]
        for session in sessions
        where session.startedAt >= window.start && session.startedAt < window.end {
            totals[calendar.component(.hour, from: session.startedAt), default: 0] += session.focusedSeconds
        }

        var seenHours = Set<Int>()
        return (0..<24).compactMap { index in
            guard let start = calendar.date(byAdding: .hour, value: index, to: window.start) else {
                return nil
            }
            let hour = calendar.component(.hour, from: start)
            // On a fall-back day the same clock hour walks by twice; keep one
            // bucket per hour so ids stay unique.
            guard seenHours.insert(hour).inserted else { return nil }
            return HourBucket(startsAt: start, clockHour: hour, focusedSeconds: totals[hour] ?? 0)
        }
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
