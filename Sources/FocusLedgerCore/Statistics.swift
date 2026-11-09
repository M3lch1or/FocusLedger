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

    /// Preserves history order and computes calendar boundaries only once.
    public static func sessions(
        inLedgerMonthContaining day: Date,
        from sessions: [FocusSession],
        dayStartHour: Int,
        calendar: Calendar = .current
    ) -> [FocusSession] {
        guard let month = calendar.dateInterval(of: .month, for: day),
              let start = calendar.date(byAdding: .hour, value: dayStartHour, to: month.start),
              let end = calendar.date(byAdding: .hour, value: dayStartHour, to: month.end) else { return [] }
        return sessions.filter { $0.startedAt >= start && $0.startedAt < end }
    }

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
                displayName = pName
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

    // MARK: - Contribution Heatmap

    /// Selected ledger month, capped at today. Only days with positive total work
    /// contribute to the working-day count and the daily average denominator.
    public static func currentMonthWorkSummary(
        from sessions: [FocusSession],
        dayStartHour: Int,
        containingLedgerDay: Date? = nil,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> MonthlyWorkSummary {
        let day = ledgerDay(of: today, dayStartHour: dayStartHour, calendar: calendar)
        let selected = calendar.startOfDay(for: containingLedgerDay ?? day)
        let month = calendar.dateInterval(of: .month, for: selected)
        let monthStart = month?.start ?? selected
        let monthLast = calendar.date(byAdding: .day, value: -1, to: month?.end ?? selected) ?? selected
        let cutoff = min(day, monthLast)
        let elapsedDays = max(1, (calendar.dateComponents([.day], from: monthStart, to: cutoff).day ?? 0) + 1)
        let end = interval(ofLedgerDay: cutoff, dayStartHour: dayStartHour, calendar: calendar).end
        let monthly = self.sessions(
            inLedgerMonthContaining: selected,
            from: sessions,
            dayStartHour: dayStartHour,
            calendar: calendar
        ).filter { $0.startedAt < end }
        var dailyWork: [Date: TimeInterval] = [:]
        for session in monthly {
            let ledger = ledgerDay(of: session.startedAt, dayStartHour: dayStartHour, calendar: calendar)
            dailyWork[ledger, default: 0] += session.focusedSeconds + (session.restedSeconds ?? 0)
        }
        return MonthlyWorkSummary(
            totalWorkSeconds: dailyWork.values.reduce(0, +),
            elapsedDays: elapsedDays,
            workingDays: dailyWork.values.filter { $0 > 0 }.count
        )
    }

    /// Selected Monday–Sunday week, capped at today, including recorded rest.
    public static func currentWeekWorkSummary(
        from sessions: [FocusSession],
        dayStartHour: Int,
        containingLedgerDay: Date? = nil,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> WeeklyWorkSummary {
        let day = ledgerDay(of: today, dayStartHour: dayStartHour, calendar: calendar)
        let selected = calendar.startOfDay(for: containingLedgerDay ?? day)
        let daysSinceMonday = (calendar.component(.weekday, from: selected) + 5) % 7
        let weekStart = calendar.date(byAdding: .day, value: -daysSinceMonday, to: selected) ?? selected
        let weekLast = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? selected
        let cutoff = min(day, weekLast)
        // Reject unrelated history before doing per-session calendar work.
        // Shift each midnight separately: adding a day to an already-shifted
        // boundary can produce a different instant across a DST transition.
        let start = calendar.date(byAdding: .hour, value: dayStartHour, to: weekStart) ?? weekStart
        let nextDay = calendar.date(byAdding: .day, value: 1, to: cutoff) ?? cutoff.addingTimeInterval(86_400)
        let end = calendar.date(byAdding: .hour, value: dayStartHour, to: nextDay) ?? nextDay
        var dailyWork: [Date: TimeInterval] = [:]
        for session in sessions where session.startedAt >= start && session.startedAt < end {
            let ledger = ledgerDay(of: session.startedAt, dayStartHour: dayStartHour, calendar: calendar)
            guard ledger >= weekStart, ledger <= cutoff else { continue }
            dailyWork[ledger, default: 0] += session.focusedSeconds + (session.restedSeconds ?? 0)
        }
        return WeeklyWorkSummary(
            totalWorkSeconds: dailyWork.values.reduce(0, +),
            elapsedDays: max(1, (calendar.dateComponents([.day], from: weekStart, to: cutoff).day ?? 0) + 1),
            workingDays: dailyWork.values.filter { $0 > 0 }.count
        )
    }

    /// Work-time levels: zero, below 4h, 4–7h, and at least 7h.
    public static func heatmapLevel(for seconds: TimeInterval) -> Int {
        if seconds <= 0 { return 0 }
        if seconds < 14_400 { return 1 }
        if seconds < 25_200 { return 2 }
        return 3
    }

    /// Computes contribution heatmap grid data and habit streaks across recent weeks (default 52 weeks = 1 full year).
    public static func heatmapData(
        from sessions: [FocusSession],
        endingOn referenceDate: Date = Date(),
        weeksCount: Int = 52,
        dayStartHour: Int,
        calendar: Calendar = .current
    ) -> HeatmapData {
        let targetEndLedgerDay = ledgerDay(of: referenceDate, dayStartHour: dayStartHour, calendar: calendar)

        // Group work time by the same ledger day as the daily statistics.
        // Unknown rest in legacy records contributes zero, never an estimate.
        var dailyWorkMap: [Date: TimeInterval] = [:]
        var dailyCountMap: [Date: Int] = [:]
        for session in sessions {
            let sDay = ledgerDay(of: session.startedAt, dayStartHour: dayStartHour, calendar: calendar)
            dailyWorkMap[sDay, default: 0] += session.focusedSeconds + (session.restedSeconds ?? 0)
            dailyCountMap[sDay, default: 0] += 1
        }

        // 2. Align to calendar weeks (Monday = 0 ... Sunday = 6)
        let weekday = calendar.component(.weekday, from: targetEndLedgerDay)
        let weekdayIndex = (weekday + 5) % 7
        let endMonday = calendar.date(byAdding: .day, value: -weekdayIndex, to: targetEndLedgerDay) ?? targetEndLedgerDay
        let startMonday = calendar.date(byAdding: .day, value: -(weeksCount - 1) * 7, to: endMonday) ?? endMonday

        var weeks: [HeatmapWeek] = []
        var totalPastDays = 0
        var activeDays = 0
        var windowTotalWorkSeconds: TimeInterval = 0
        var lastSeenMonth = -1

        for w in 0..<weeksCount {
            guard let weekMonday = calendar.date(byAdding: .day, value: w * 7, to: startMonday) else { continue }
            var days: [HeatmapDay] = []
            var monthForLabel: String? = nil

            for d in 0..<7 {
                guard let dayDate = calendar.date(byAdding: .day, value: d, to: weekMonday) else { continue }
                let isFuture = dayDate > targetEndLedgerDay
                let workSec = isFuture ? 0 : (dailyWorkMap[dayDate] ?? 0)
                let count = isFuture ? 0 : (dailyCountMap[dayDate] ?? 0)
                let level = isFuture ? 0 : heatmapLevel(for: workSec)

                if !isFuture {
                    totalPastDays += 1
                    if workSec > 0 {
                        activeDays += 1
                        windowTotalWorkSeconds += workSec
                    }
                }

                let currentMonth = calendar.component(.month, from: dayDate)
                let dayOfMonth = calendar.component(.day, from: dayDate)

                if (dayOfMonth == 1 || (w == 0 && d == 0)) && currentMonth != lastSeenMonth {
                    monthForLabel = "\(currentMonth)月"
                    lastSeenMonth = currentMonth
                }

                days.append(
                    HeatmapDay(
                        date: dayDate,
                        totalWorkSeconds: workSec,
                        sessionCount: count,
                        level: level,
                        weekdayIndex: d,
                        isFuture: isFuture
                    )
                )
            }

            weeks.append(HeatmapWeek(weekIndex: w, days: days, monthLabel: monthForLabel))
        }

        // 3. Compute streaks (current & longest) across all session history
        let allActiveDays = dailyWorkMap
            .filter { $0.value > 0 }
            .keys
            .sorted()

        var longestStreak = 0
        var currentStreak = 0

        if !allActiveDays.isEmpty {
            var streak = 1
            longestStreak = 1
            for i in 1..<allActiveDays.count {
                let prev = allActiveDays[i - 1]
                let curr = allActiveDays[i]
                let diff = calendar.dateComponents([.day], from: prev, to: curr).day ?? 0
                if diff == 1 {
                    streak += 1
                    longestStreak = max(longestStreak, streak)
                } else if diff > 1 {
                    streak = 1
                }
            }

            let todayHasWork = (dailyWorkMap[targetEndLedgerDay] ?? 0) > 0
            let yesterday = calendar.date(byAdding: .day, value: -1, to: targetEndLedgerDay) ?? targetEndLedgerDay
            let yesterdayHasWork = (dailyWorkMap[yesterday] ?? 0) > 0

            if todayHasWork {
                var cursor = targetEndLedgerDay
                while (dailyWorkMap[cursor] ?? 0) > 0 {
                    currentStreak += 1
                    guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
                    cursor = prev
                }
            } else if yesterdayHasWork {
                var cursor = yesterday
                while (dailyWorkMap[cursor] ?? 0) > 0 {
                    currentStreak += 1
                    guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
                    cursor = prev
                }
            }
        }

        return HeatmapData(
            weeks: weeks,
            totalDays: totalPastDays,
            activeDays: activeDays,
            totalWorkSeconds: windowTotalWorkSeconds,
            currentStreak: currentStreak,
            longestStreak: longestStreak
        )
    }

    /// Computes contribution heatmap grid data for a specific full calendar year (from Jan 1 to Dec 31).
    public static func calendarYearHeatmapData(
        from sessions: [FocusSession],
        year: Int,
        dayStartHour: Int,
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> HeatmapData {
        let todayLedgerDay = ledgerDay(of: today, dayStartHour: dayStartHour, calendar: calendar)

        // Group work time by the same ledger day as the daily statistics.
        // Unknown rest in legacy records contributes zero, never an estimate.
        var dailyWorkMap: [Date: TimeInterval] = [:]
        var dailyCountMap: [Date: Int] = [:]
        for session in sessions {
            let sDay = ledgerDay(of: session.startedAt, dayStartHour: dayStartHour, calendar: calendar)
            dailyWorkMap[sDay, default: 0] += session.focusedSeconds + (session.restedSeconds ?? 0)
            dailyCountMap[sDay, default: 0] += 1
        }

        // 2. January 1 and December 31 bounds
        var jan1Comps = DateComponents()
        jan1Comps.year = year
        jan1Comps.month = 1
        jan1Comps.day = 1
        let jan1 = calendar.date(from: jan1Comps) ?? Date()

        var dec31Comps = DateComponents()
        dec31Comps.year = year
        dec31Comps.month = 12
        dec31Comps.day = 31
        let dec31 = calendar.date(from: dec31Comps) ?? jan1

        // Weekday index (0 = Monday, ..., 6 = Sunday)
        let jan1Weekday = calendar.component(.weekday, from: jan1)
        let jan1WeekdayIndex = (jan1Weekday + 5) % 7
        let startMonday = calendar.date(byAdding: .day, value: -jan1WeekdayIndex, to: jan1) ?? jan1

        let dec31Weekday = calendar.component(.weekday, from: dec31)
        let dec31WeekdayIndex = (dec31Weekday + 5) % 7
        let endSunday = calendar.date(byAdding: .day, value: (6 - dec31WeekdayIndex), to: dec31) ?? dec31

        let totalDaysBetween = (calendar.dateComponents([.day], from: startMonday, to: endSunday).day ?? 0) + 1
        let weeksCount = max(1, totalDaysBetween / 7)

        var weeks: [HeatmapWeek] = []
        var totalPastDays = 0
        var activeDays = 0
        var yearTotalWorkSeconds: TimeInterval = 0
        var markedMonths: Set<Int> = []

        for w in 0..<weeksCount {
            guard let weekMonday = calendar.date(byAdding: .day, value: w * 7, to: startMonday) else { continue }
            var days: [HeatmapDay] = []
            var monthForLabel: String? = nil

            for d in 0..<7 {
                guard let dayDate = calendar.date(byAdding: .day, value: d, to: weekMonday) else { continue }
                let dayYear = calendar.component(.year, from: dayDate)
                let dayMonth = calendar.component(.month, from: dayDate)
                let dayOfMonth = calendar.component(.day, from: dayDate)

                let isOutOfYear = (dayYear != year)
                let isFuture = !isOutOfYear && (dayDate > todayLedgerDay)
                let workSec = (isOutOfYear || isFuture) ? 0 : (dailyWorkMap[dayDate] ?? 0)
                let count = (isOutOfYear || isFuture) ? 0 : (dailyCountMap[dayDate] ?? 0)
                let level = (isOutOfYear || isFuture) ? 0 : heatmapLevel(for: workSec)

                if !isOutOfYear && !isFuture {
                    totalPastDays += 1
                    if workSec > 0 {
                        activeDays += 1
                        yearTotalWorkSeconds += workSec
                    }
                }

                // If day 1 of month occurs in this week and belongs to this year, label it
                if !isOutOfYear && dayOfMonth == 1 && !markedMonths.contains(dayMonth) {
                    monthForLabel = "\(dayMonth)月"
                    markedMonths.insert(dayMonth)
                }

                days.append(
                    HeatmapDay(
                        date: dayDate,
                        totalWorkSeconds: workSec,
                        sessionCount: count,
                        level: level,
                        weekdayIndex: d,
                        isFuture: isFuture,
                        isOutOfYear: isOutOfYear
                    )
                )
            }

            // Fallback for week 0: if Jan 1 is in week 0 and hasn't been labeled yet
            if w == 0 && monthForLabel == nil && !markedMonths.contains(1) {
                monthForLabel = "1月"
                markedMonths.insert(1)
            }

            weeks.append(HeatmapWeek(weekIndex: w, days: days, monthLabel: monthForLabel))
        }

        // 3. Streaks calculation
        let allActiveDays = dailyWorkMap
            .filter { $0.value > 0 }
            .keys
            .sorted()

        var longestStreak = 0
        var currentStreak = 0

        if !allActiveDays.isEmpty {
            var streak = 1
            longestStreak = 1
            for i in 1..<allActiveDays.count {
                let prev = allActiveDays[i - 1]
                let curr = allActiveDays[i]
                let diff = calendar.dateComponents([.day], from: prev, to: curr).day ?? 0
                if diff == 1 {
                    streak += 1
                    longestStreak = max(longestStreak, streak)
                } else if diff > 1 {
                    streak = 1
                }
            }

            let todayHasWork = (dailyWorkMap[todayLedgerDay] ?? 0) > 0
            let yesterday = calendar.date(byAdding: .day, value: -1, to: todayLedgerDay) ?? todayLedgerDay
            let yesterdayHasWork = (dailyWorkMap[yesterday] ?? 0) > 0

            if todayHasWork {
                var cursor = todayLedgerDay
                while (dailyWorkMap[cursor] ?? 0) > 0 {
                    currentStreak += 1
                    guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
                    cursor = prev
                }
            } else if yesterdayHasWork {
                var cursor = yesterday
                while (dailyWorkMap[cursor] ?? 0) > 0 {
                    currentStreak += 1
                    guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
                    cursor = prev
                }
            }
        }

        return HeatmapData(
            weeks: weeks,
            totalDays: totalPastDays,
            activeDays: activeDays,
            totalWorkSeconds: yearTotalWorkSeconds,
            currentStreak: currentStreak,
            longestStreak: longestStreak
        )
    }

    /// Fast O(N) calculation of current consecutive daily streak ending today or yesterday.
    public static func currentStreak(
        from sessions: [FocusSession],
        dayStartHour: Int,
        today: Date = Date(),
        calendar: Calendar = Calendar.current
    ) -> Int {
        let todayLedgerDay = ledgerDay(of: today, dayStartHour: dayStartHour, calendar: calendar)
        var dailyFocusMap: [Date: TimeInterval] = [:]
        for session in sessions where session.focusedSeconds > 0 {
            let day = ledgerDay(of: session.startedAt, dayStartHour: dayStartHour, calendar: calendar)
            dailyFocusMap[day, default: 0] += session.focusedSeconds
        }

        let todayHasFocus = (dailyFocusMap[todayLedgerDay] ?? 0) > 0
        let yesterday = calendar.date(byAdding: .day, value: -1, to: todayLedgerDay) ?? todayLedgerDay
        let yesterdayHasFocus = (dailyFocusMap[yesterday] ?? 0) > 0

        var currentStreak = 0
        if todayHasFocus {
            var cursor = todayLedgerDay
            while (dailyFocusMap[cursor] ?? 0) > 0 {
                currentStreak += 1
                guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
                cursor = prev
            }
        } else if yesterdayHasFocus {
            var cursor = yesterday
            while (dailyFocusMap[cursor] ?? 0) > 0 {
                currentStreak += 1
                guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
                cursor = prev
            }
        }
        return currentStreak
    }
}

// MARK: - Contribution Heatmap Models

public struct MonthlyWorkSummary: Equatable, Sendable {
    public let totalWorkSeconds: TimeInterval
    public let elapsedDays: Int
    public let workingDays: Int
    public var averageDailyWorkSeconds: TimeInterval {
        workingDays > 0 ? totalWorkSeconds / Double(workingDays) : 0
    }
}

public struct WeeklyWorkSummary: Equatable, Sendable {
    public let totalWorkSeconds: TimeInterval
    public let elapsedDays: Int
    public let workingDays: Int
    public var averageDailyWorkSeconds: TimeInterval {
        workingDays > 0 ? totalWorkSeconds / Double(workingDays) : 0
    }
}

public struct HeatmapDay: Identifiable, Equatable, Sendable {
    public var id: Date { date }
    public let date: Date
    public let totalWorkSeconds: TimeInterval
    public let sessionCount: Int
    public let level: Int
    public let weekdayIndex: Int // 0 (Mon) ... 6 (Sun)
    public let isFuture: Bool
    public let isOutOfYear: Bool

    public init(
        date: Date,
        totalWorkSeconds: TimeInterval,
        sessionCount: Int,
        level: Int,
        weekdayIndex: Int,
        isFuture: Bool = false,
        isOutOfYear: Bool = false
    ) {
        self.date = date
        self.totalWorkSeconds = totalWorkSeconds
        self.sessionCount = sessionCount
        self.level = level
        self.weekdayIndex = weekdayIndex
        self.isFuture = isFuture
        self.isOutOfYear = isOutOfYear
    }
}

public struct HeatmapWeek: Identifiable, Equatable, Sendable {
    public var id: Int { weekIndex }
    public let weekIndex: Int
    public let days: [HeatmapDay]
    public let monthLabel: String?

    public init(weekIndex: Int, days: [HeatmapDay], monthLabel: String? = nil) {
        self.weekIndex = weekIndex
        self.days = days
        self.monthLabel = monthLabel
    }
}

public struct HeatmapData: Equatable, Sendable {
    public let weeks: [HeatmapWeek]
    public let totalDays: Int
    public let activeDays: Int
    public let totalWorkSeconds: TimeInterval
    public let currentStreak: Int
    public let longestStreak: Int

    public var completionRatePercent: Int {
        guard totalDays > 0 else { return 0 }
        return Int((Double(activeDays) / Double(totalDays) * 100).rounded())
    }

    public init(
        weeks: [HeatmapWeek],
        totalDays: Int,
        activeDays: Int,
        totalWorkSeconds: TimeInterval,
        currentStreak: Int,
        longestStreak: Int
    ) {
        self.weeks = weeks
        self.totalDays = totalDays
        self.activeDays = activeDays
        self.totalWorkSeconds = totalWorkSeconds
        self.currentStreak = currentStreak
        self.longestStreak = longestStreak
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
