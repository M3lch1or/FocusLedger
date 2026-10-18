import Foundation

public struct AreaSummary: Identifiable, Equatable, Sendable {
    public var id: String { "\(areaID.uuidString)-\(areaName)-\(colorHex)" }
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

public struct ProjectSummary: Identifiable, Equatable, Sendable {
    public var id: String { "\(projectID?.uuidString ?? "none")-\(projectName)" }
    public let projectID: UUID?
    public let projectName: String
    public let colorHex: String
    public let focusedSeconds: TimeInterval

    public init(projectID: UUID?, projectName: String, colorHex: String = "#0A84FF", focusedSeconds: TimeInterval) {
        self.projectID = projectID
        self.projectName = projectName
        self.colorHex = colorHex
        self.focusedSeconds = focusedSeconds
    }
}

public struct AreaDetailSummary: Identifiable, Equatable, Sendable {
    public var id: String { "\(areaID.uuidString)-\(areaName)" }
    public let areaID: UUID
    public let areaName: String
    public let colorHex: String
    public let totalFocusedSeconds: TimeInterval
    public let projectSummaries: [ProjectSummary]

    public init(
        areaID: UUID,
        areaName: String,
        colorHex: String,
        totalFocusedSeconds: TimeInterval,
        projectSummaries: [ProjectSummary]
    ) {
        self.areaID = areaID
        self.areaName = areaName
        self.colorHex = colorHex
        self.totalFocusedSeconds = totalFocusedSeconds
        self.projectSummaries = projectSummaries
    }
}

public struct WorkCategorySummary: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let colorHex: String
    public let seconds: TimeInterval
}

/// A colored interval within one clock hour for the 0–60 minute timeline.
public struct WorkMinuteBlock: Identifiable, Equatable, Sendable {
    public let id: String
    public let hourStart: Date
    public let hourEnd: Date
    public let minuteStart: Double
    public let minuteEnd: Double
    public let categoryID: String
    public let colorHex: String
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
    public static let restCategoryID = "rest"
    public static let restColorHex = "#34C759"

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
        summaries(
            fromDaySessions: self.sessions(
                on: day,
                from: sessions,
                dayStartHour: dayStartHour,
                calendar: calendar
            )
        )
    }

    /// Summarizes an already-filtered day's session list, so callers that need
    /// the day list anyway (sessions, total, hourly) filter the history once.
    public static func summaries(fromDaySessions daily: [FocusSession]) -> [AreaSummary] {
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
        total(
            fromDaySessions: self.sessions(
                on: day,
                from: sessions,
                dayStartHour: dayStartHour,
                calendar: calendar
            )
        )
    }

    /// Totals an already-filtered day's session list.
    public static func total(fromDaySessions daily: [FocusSession]) -> TimeInterval {
        daily.reduce(0) { $0 + $1.focusedSeconds }
    }

    /// Only recorded rest contributes; legacy sessions have an unknown rest duration.
    public static func restTotal(fromDaySessions daily: [FocusSession]) -> TimeInterval {
        daily.reduce(0) { $0 + ($1.restedSeconds ?? 0) }
    }

    public static func workTotal(fromDaySessions daily: [FocusSession]) -> TimeInterval {
        total(fromDaySessions: daily) + restTotal(fromDaySessions: daily)
    }

    /// Helper to resolve the effective color for a session's project.
    public static func resolveProjectColor(session: FocusSession, areas: [FocusArea] = []) -> String? {
        if let hex = session.projectColorHex, !hex.isEmpty {
            return hex
        }
        if let projID = session.projectID {
            for area in areas {
                if let proj = area.projects.first(where: { $0.id == projID }) {
                    return proj.colorHex
                }
            }
        }
        if let projName = session.projectName {
            for area in areas where area.id == session.areaID {
                if let proj = area.projects.first(where: { $0.name == projName }) {
                    return proj.colorHex
                }
            }
        }
        return nil
    }

    /// Focus areas keep their configured colors; recorded rest is a separate green category.
    public static func workSummaries(fromDaySessions daily: [FocusSession]) -> [WorkCategorySummary] {
        var categories = summaries(fromDaySessions: daily).filter { $0.focusedSeconds > 0 }.map {
            WorkCategorySummary(id: $0.id, name: $0.areaName, colorHex: $0.colorHex, seconds: $0.focusedSeconds)
        }
        let rest = restTotal(fromDaySessions: daily)
        if rest > 0 {
            categories.append(WorkCategorySummary(
                id: restCategoryID,
                name: "休息",
                colorHex: restColorHex,
                seconds: rest
            ))
        }
        return categories
    }

    /// Sub-projects keep their configured colors; unassigned sessions group under their area.
    public static func projectWorkSummaries(
        fromDaySessions daily: [FocusSession],
        areas: [FocusArea] = []
    ) -> [WorkCategorySummary] {
        var categories: [WorkCategorySummary] = []
        let grouped = Dictionary(grouping: daily) { session -> String in
            let pName = session.projectName?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let pName, !pName.isEmpty {
                return "\(session.areaID.uuidString)-\(pName)"
            } else {
                return "\(session.areaID.uuidString)-unassigned"
            }
        }

        for (_, sessions) in grouped {
            guard let sample = sessions.first else { continue }
            let total = sessions.reduce(0) { $0 + $1.focusedSeconds }
            guard total > 0 else { continue }
            let pName = sample.projectName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName: String
            let colorHex: String
            let id: String

            if let pName, !pName.isEmpty {
                displayName = "\(sample.areaName) · \(pName)"
                colorHex = resolveProjectColor(session: sample, areas: areas) ?? sample.areaColorHex
                id = sample.projectID?.uuidString ?? "\(sample.areaID.uuidString)-\(pName)"
            } else {
                displayName = "\(sample.areaName) (未细分)"
                colorHex = sample.areaColorHex
                id = "\(sample.areaID.uuidString)-unassigned"
            }

            categories.append(WorkCategorySummary(
                id: id,
                name: displayName,
                colorHex: colorHex,
                seconds: total
            ))
        }

        categories.sort { $0.seconds > $1.seconds }

        let rest = restTotal(fromDaySessions: daily)
        if rest > 0 {
            categories.append(WorkCategorySummary(
                id: restCategoryID,
                name: "休息",
                colorHex: restColorHex,
                seconds: rest
            ))
        }

        return categories
    }

    /// Splits real focus/rest intervals at clock-hour boundaries. Older records
    /// lack pause intervals, so their first `focusedSeconds` from `startedAt`
    /// and `restedSeconds` from `endedAt` are the best available placement.
    public static func workMinuteBlocks(
        fromDaySessions daily: [FocusSession],
        on day: Date,
        dayStartHour: Int,
        calendar: Calendar = .current,
        granularity: ChartGranularity = .overview,
        areas: [FocusArea] = []
    ) -> [WorkMinuteBlock] {
        let window = interval(ofLedgerDay: day, dayStartHour: dayStartHour, calendar: calendar)
        var blocks: [WorkMinuteBlock] = []

        for session in daily {
            let categoryID: String
            let colorHex: String

            if granularity == .detailed {
                let pName = session.projectName?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let pName, !pName.isEmpty {
                    categoryID = session.projectID?.uuidString ?? "\(session.areaID.uuidString)-\(pName)"
                    colorHex = resolveProjectColor(session: session, areas: areas) ?? session.areaColorHex
                } else {
                    categoryID = "\(session.areaID.uuidString)-unassigned"
                    colorHex = session.areaColorHex
                }
            } else {
                categoryID = "\(session.areaID.uuidString)-\(session.areaName)-\(session.areaColorHex)"
                colorHex = session.areaColorHex
            }

            let focusIntervals: [TimedSegment]
            if let exact = session.focusSegments {
                focusIntervals = exact
            } else {
                let duration = max(0, min(session.focusedSeconds, session.endedAt.timeIntervalSince(session.startedAt)))
                focusIntervals = duration > 0
                    ? [TimedSegment(startedAt: session.startedAt, endedAt: session.startedAt.addingTimeInterval(duration))]
                    : []
            }
            for (index, segment) in focusIntervals.enumerated() {
                appendMinuteBlocks(
                    for: segment,
                    idPrefix: "\(session.id.uuidString)-focus-\(index)",
                    categoryID: categoryID,
                    colorHex: colorHex,
                    window: window,
                    calendar: calendar,
                    to: &blocks
                )
            }

            let restIntervals: [TimedSegment]
            if let exact = session.restSegments {
                restIntervals = exact
            } else if let duration = session.restedSeconds, duration > 0 {
                restIntervals = [TimedSegment(
                    startedAt: session.endedAt,
                    endedAt: session.endedAt.addingTimeInterval(duration)
                )]
            } else {
                restIntervals = []
            }
            for (index, segment) in restIntervals.enumerated() {
                appendMinuteBlocks(
                    for: segment,
                    idPrefix: "\(session.id.uuidString)-rest-\(index)",
                    categoryID: restCategoryID,
                    colorHex: restColorHex,
                    window: window,
                    calendar: calendar,
                    to: &blocks
                )
            }
        }

        // Draw rest first so overlapping manually backfilled rest does not hide focus.
        return blocks.sorted {
            if $0.categoryID == restCategoryID && $1.categoryID != restCategoryID { return true }
            if $0.categoryID != restCategoryID && $1.categoryID == restCategoryID { return false }
            if $0.hourStart != $1.hourStart { return $0.hourStart < $1.hourStart }
            return $0.minuteStart < $1.minuteStart
        }
    }

    private static func appendMinuteBlocks(
        for segment: TimedSegment,
        idPrefix: String,
        categoryID: String,
        colorHex: String,
        window: DateInterval,
        calendar: Calendar,
        to blocks: inout [WorkMinuteBlock]
    ) {
        var cursor = max(segment.startedAt, window.start)
        let end = min(segment.endedAt, window.end)
        guard cursor < end else { return }

        while cursor < end {
            guard let hour = calendar.dateInterval(of: .hour, for: cursor) else { break }
            let sliceEnd = min(end, hour.end)
            blocks.append(WorkMinuteBlock(
                id: "\(idPrefix)-\(hour.start.timeIntervalSince1970)",
                hourStart: hour.start,
                hourEnd: hour.end,
                minuteStart: cursor.timeIntervalSince(hour.start) / 60,
                minuteEnd: sliceEnd.timeIntervalSince(hour.start) / 60,
                categoryID: categoryID,
                colorHex: colorHex
            ))
            cursor = sliceEnd
        }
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
        hourlyTotals(
            fromDaySessions: self.sessions(
                on: day,
                from: sessions,
                dayStartHour: dayStartHour,
                calendar: calendar
            ),
            on: day,
            dayStartHour: dayStartHour,
            calendar: calendar
        )
    }

    /// Buckets an already-filtered day's session list; `day` and
    /// `dayStartHour` only anchor the bucket windows, not the filtering.
    public static func hourlyTotals(
        fromDaySessions daily: [FocusSession],
        on day: Date,
        dayStartHour: Int,
        calendar: Calendar = .current
    ) -> [HourBucket] {
        let window = interval(ofLedgerDay: day, dayStartHour: dayStartHour, calendar: calendar)
        var totals: [Int: TimeInterval] = [:]
        for session in daily {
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

    private struct ProjectKey: Hashable {
        let projectID: UUID?
        let projectName: String
        let colorHex: String
    }

    public static func areaDetailSummaries(
        fromDaySessions daily: [FocusSession],
        areas: [FocusArea] = []
    ) -> [AreaDetailSummary] {
        let groupedByArea = Dictionary(grouping: daily) {
            SummaryKey(areaID: $0.areaID, areaName: $0.areaName, colorHex: $0.areaColorHex)
        }

        return groupedByArea.map { areaKey, areaSessions in
            let totalSeconds = areaSessions.reduce(0) { $0 + $1.focusedSeconds }

            let groupedByProject = Dictionary(grouping: areaSessions) { session in
                let color = resolveProjectColor(session: session, areas: areas) ?? areaKey.colorHex
                return ProjectKey(
                    projectID: session.projectID,
                    projectName: session.projectName ?? "未细分",
                    colorHex: color
                )
            }

            let projectSummaries = groupedByProject.map { projKey, projSessions in
                ProjectSummary(
                    projectID: projKey.projectID,
                    projectName: projKey.projectName,
                    colorHex: projKey.colorHex,
                    focusedSeconds: projSessions.reduce(0) { $0 + $1.focusedSeconds }
                )
            }.sorted { $0.focusedSeconds > $1.focusedSeconds }

            return AreaDetailSummary(
                areaID: areaKey.areaID,
                areaName: areaKey.areaName,
                colorHex: areaKey.colorHex,
                totalFocusedSeconds: totalSeconds,
                projectSummaries: projectSummaries
            )
        }.sorted { $0.totalFocusedSeconds > $1.totalFocusedSeconds }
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
