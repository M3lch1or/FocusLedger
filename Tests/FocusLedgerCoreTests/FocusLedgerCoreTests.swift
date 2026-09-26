import Foundation
import Testing
@testable import FocusLedgerCore

private func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}

private func moment(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    _ hour: Int,
    _ minute: Int = 0,
    calendar: Calendar
) -> Date {
    calendar.date(
        from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
    )!
}

private func session(
    areaID: UUID,
    startingAt start: Date,
    minutes: Double,
    completed: Bool = true
) -> FocusSession {
    FocusSession(
        areaID: areaID,
        areaName: "算法",
        areaColorHex: "#0A84FF",
        startedAt: start,
        endedAt: start.addingTimeInterval(minutes * 60),
        focusedSeconds: minutes * 60,
        plannedSeconds: minutes * 60,
        completed: completed
    )
}

@Test func durationFormatting() {
    #expect(DurationText.timer(5) == "00:05")
    #expect(DurationText.timer(65) == "01:05")
    #expect(DurationText.timer(3_665) == "1:01:05")
    #expect(DurationText.readable(5_400) == "1 小时 30 分钟")
}

@Test func dailyStatisticsGroupByArea() {
    let calendar = utcCalendar()
    let day = moment(2023, 11, 14, 0, calendar: calendar)
    let areaID = UUID()
    let sessions = [
        session(areaID: areaID, startingAt: moment(2023, 11, 14, 9, calendar: calendar), minutes: 30, completed: false),
        session(areaID: areaID, startingAt: moment(2023, 11, 14, 14, calendar: calendar), minutes: 50),
    ]

    let summaries = FocusStatistics.summaries(
        on: day,
        from: sessions,
        dayStartHour: 5,
        calendar: calendar
    )
    #expect(summaries.count == 1)
    #expect(summaries.first?.focusedSeconds == 4_800)
    #expect(FocusStatistics.total(on: day, from: sessions, dayStartHour: 5, calendar: calendar) == 4_800)
}

@Test func workPeriodAddsRecordedRestWithoutEstimatingLegacyRest() {
    let calendar = utcCalendar()
    let day = moment(2023, 11, 14, 0, calendar: calendar)
    let areaID = UUID()
    var sessions = (0..<4).map { hour in
        session(
            areaID: areaID,
            startingAt: moment(2023, 11, 14, 9 + hour, calendar: calendar),
            minutes: 50
        )
    }
    for index in sessions.indices { sessions[index].restedSeconds = 10 * 60 }
    let daily = FocusStatistics.sessions(on: day, from: sessions, dayStartHour: 5, calendar: calendar)

    #expect(FocusStatistics.total(fromDaySessions: daily) == 200 * 60)
    #expect(FocusStatistics.restTotal(fromDaySessions: daily) == 40 * 60)
    #expect(FocusStatistics.workTotal(fromDaySessions: daily) == 240 * 60)

    var legacy = sessions[0]
    legacy.restedSeconds = nil
    let withLegacy = daily + [legacy]
    #expect(FocusStatistics.restTotal(fromDaySessions: withLegacy) == 40 * 60)
    #expect(withLegacy.contains { $0.restedSeconds == nil })
}

@Test func workCategoriesKeepAreaColorsAndPlaceRestInItsStartHour() {
    let calendar = utcCalendar()
    let day = moment(2023, 11, 14, 0, calendar: calendar)
    let redArea = UUID()
    let blueArea = UUID()
    var red = FocusSession(
        areaID: redArea,
        areaName: "算法题",
        areaColorHex: "#FF0000",
        startedAt: moment(2023, 11, 14, 9, 10, calendar: calendar),
        endedAt: moment(2023, 11, 14, 10, calendar: calendar),
        focusedSeconds: 50 * 60,
        plannedSeconds: 50 * 60,
        completed: true,
        restedSeconds: 10 * 60
    )
    var blue = FocusSession(
        areaID: blueArea,
        areaName: "阅读",
        areaColorHex: "#0000FF",
        startedAt: moment(2023, 11, 14, 10, 15, calendar: calendar),
        endedAt: moment(2023, 11, 14, 10, 35, calendar: calendar),
        focusedSeconds: 20 * 60,
        plannedSeconds: 20 * 60,
        completed: true,
        restedSeconds: 5 * 60
    )
    let daily = [red, blue]
    let summaries = FocusStatistics.workSummaries(fromDaySessions: daily)
    #expect(summaries.count == 3)
    #expect(summaries.first(where: { $0.name == "算法题" })?.colorHex == "#FF0000")
    #expect(summaries.first(where: { $0.name == "阅读" })?.seconds == 1200.0)
    #expect(summaries.first(where: { $0.name == "休息" })?.seconds == 900.0)
    #expect(summaries.first(where: { $0.name == "休息" })?.colorHex == FocusStatistics.restColorHex)

    let blocks = FocusStatistics.workMinuteBlocks(
        fromDaySessions: daily,
        on: day,
        dayStartHour: 5,
        calendar: calendar
    )
    #expect(blocks.count == 4)
    #expect(blocks.first(where: { $0.colorHex == "#FF0000" })?.minuteStart == 10.0)
    #expect(blocks.first(where: { $0.colorHex == "#FF0000" })?.minuteEnd == 60.0)
    #expect(blocks.first(where: { $0.colorHex == "#0000FF" })?.minuteStart == 15.0)
    #expect(blocks.first(where: { $0.categoryID == FocusStatistics.restCategoryID })?.hourStart == moment(2023, 11, 14, 10, calendar: calendar))
    #expect(blocks.reduce(0) { $0 + ($1.minuteEnd - $1.minuteStart) } == 85.0)

    red.restedSeconds = nil
    blue.restedSeconds = nil
    #expect(FocusStatistics.workSummaries(fromDaySessions: [red, blue]).contains { $0.name == "休息" } == false)
}

@Test func minuteBlocksSplitAcrossHoursAndLeavePausedTimeBlank() {
    let calendar = utcCalendar()
    let day = moment(2023, 11, 14, 0, calendar: calendar)
    let at: (Int, Int) -> Date = { hour, minute in
        moment(2023, 11, 14, hour, minute, calendar: calendar)
    }
    let record = FocusSession(
        areaID: UUID(),
        areaName: "算法题",
        areaColorHex: "#FF0000",
        startedAt: at(10, 10),
        endedAt: at(11, 10),
        focusedSeconds: 40 * 60,
        plannedSeconds: 50 * 60,
        completed: false,
        restedSeconds: 10 * 60,
        focusSegments: [
            TimedSegment(startedAt: at(10, 10), endedAt: at(10, 30)),
            TimedSegment(startedAt: at(10, 50), endedAt: at(11, 10))
        ],
        restSegments: [TimedSegment(startedAt: at(11, 10), endedAt: at(11, 20))]
    )
    let blocks = FocusStatistics.workMinuteBlocks(
        fromDaySessions: [record], on: day, dayStartHour: 5, calendar: calendar
    )
    let focus = blocks.filter { $0.categoryID != FocusStatistics.restCategoryID }
    #expect(focus.count == 3)
    #expect(focus.contains { $0.hourStart == at(10, 0) && $0.minuteStart == 10 && $0.minuteEnd == 30 })
    #expect(focus.contains { $0.hourStart == at(10, 0) && $0.minuteStart == 50 && $0.minuteEnd == 60 })
    #expect(focus.contains { $0.hourStart == at(11, 0) && $0.minuteStart == 0 && $0.minuteEnd == 10 })
    #expect(blocks.contains { $0.categoryID == FocusStatistics.restCategoryID && $0.hourStart == at(11, 0) && $0.minuteStart == 10 && $0.minuteEnd == 20 })
}

@Test func lateNightSessionsCountTowardPreviousDay() {
    let calendar = utcCalendar()
    let day = moment(2023, 11, 14, 0, calendar: calendar)
    let areaID = UUID()

    let sessions = [
        session(areaID: areaID, startingAt: moment(2023, 11, 14, 9, calendar: calendar), minutes: 50),
        // Past midnight, still part of the 14th because the boundary is 05:00.
        session(areaID: areaID, startingAt: moment(2023, 11, 15, 1, 30, calendar: calendar), minutes: 50),
        // One minute before the rollover, still the 14th.
        session(areaID: areaID, startingAt: moment(2023, 11, 15, 4, 59, calendar: calendar), minutes: 30),
    ]

    let listed = FocusStatistics.sessions(
        on: day,
        from: sessions,
        dayStartHour: 5,
        calendar: calendar
    )
    #expect(listed.count == 3)
    #expect(Set(listed.map(\.startedAt)) == Set(sessions.map(\.startedAt)))

    // 05:00 sharp belongs to the next day.
    let boundarySession = session(
        areaID: areaID,
        startingAt: moment(2023, 11, 15, 5, calendar: calendar),
        minutes: 20
    )
    #expect(FocusStatistics.sessions(on: day, from: [boundarySession], dayStartHour: 5, calendar: calendar).isEmpty)

    // And nothing leaks into the day before.
    let previousDay = moment(2023, 11, 13, 0, calendar: calendar)
    #expect(FocusStatistics.sessions(on: previousDay, from: sessions, dayStartHour: 5, calendar: calendar).isEmpty)
}

@Test func midnightBoundaryKeepsLateNightWithItsCalendarDay() {
    let calendar = utcCalendar()
    let areaID = UUID()
    let sessions = [
        session(areaID: areaID, startingAt: moment(2023, 11, 15, 1, 30, calendar: calendar), minutes: 40)
    ]

    let sameCalendarDay = moment(2023, 11, 15, 0, calendar: calendar)
    #expect(FocusStatistics.sessions(on: sameCalendarDay, from: sessions, dayStartHour: 0, calendar: calendar).count == 1)

    let previousDay = moment(2023, 11, 14, 0, calendar: calendar)
    #expect(FocusStatistics.sessions(on: previousDay, from: sessions, dayStartHour: 0, calendar: calendar).isEmpty)
}

@Test func dayWindowFollowsConfiguredBoundary() {
    let calendar = utcCalendar()
    let label = moment(2023, 11, 14, 0, calendar: calendar)

    let window = FocusStatistics.interval(ofLedgerDay: label, dayStartHour: 5, calendar: calendar)
    #expect(window.start == moment(2023, 11, 14, 5, calendar: calendar))
    #expect(window.end == moment(2023, 11, 15, 5, calendar: calendar))

    // ledgerDay(of:) is the inverse of the label: every moment maps into a window
    // that contains it.
    let lateNight = moment(2023, 11, 15, 1, 30, calendar: calendar)
    let mappedDay = FocusStatistics.ledgerDay(of: lateNight, dayStartHour: 5, calendar: calendar)
    #expect(mappedDay == moment(2023, 11, 14, 0, calendar: calendar))

    let mappedWindow = FocusStatistics.interval(ofLedgerDay: mappedDay, dayStartHour: 5, calendar: calendar)
    #expect(mappedWindow.start <= lateNight)
    #expect(lateNight < mappedWindow.end)
}

@Test func statisticsDefaultDayFollowsBoundaryAfterMidnight() {
    let calendar = utcCalendar()
    let justAfterMidnight = moment(2026, 9, 27, 0, 32, calendar: calendar)
    let previousDay = moment(2026, 9, 26, 0, calendar: calendar)
    let calendarDay = moment(2026, 9, 27, 0, calendar: calendar)

    #expect(FocusStatistics.ledgerDay(of: justAfterMidnight, dayStartHour: 4, calendar: calendar) == previousDay)
    #expect(FocusStatistics.ledgerDay(of: justAfterMidnight, dayStartHour: 1, calendar: calendar) == previousDay)
    #expect(FocusStatistics.ledgerDay(of: justAfterMidnight, dayStartHour: 0, calendar: calendar) == calendarDay)
    #expect(FocusStatistics.ledgerDay(of: moment(2026, 9, 27, 4, calendar: calendar), dayStartHour: 4, calendar: calendar) == calendarDay)
}

@Test func hourlyTotalsBucketByStartHour() {
    let calendar = utcCalendar()
    let day = moment(2023, 11, 14, 0, calendar: calendar)
    let areaID = UUID()
    let sessions = [
        session(areaID: areaID, startingAt: moment(2023, 11, 14, 9, calendar: calendar), minutes: 50),
        session(areaID: areaID, startingAt: moment(2023, 11, 14, 14, 30, calendar: calendar), minutes: 30),
        // Past midnight but still the 14th's ledger day.
        session(areaID: areaID, startingAt: moment(2023, 11, 15, 1, 30, calendar: calendar), minutes: 40),
        // 05:00 sharp belongs to the 15th and must not leak in.
        session(areaID: areaID, startingAt: moment(2023, 11, 15, 5, calendar: calendar), minutes: 20),
    ]

    let buckets = FocusStatistics.hourlyTotals(
        on: day,
        from: sessions,
        dayStartHour: 5,
        calendar: calendar
    )

    #expect(buckets.count == 24)
    // The series starts at the boundary and wraps past midnight.
    #expect(buckets.map(\.clockHour) == Array(5..<24) + Array(0..<5))
    #expect(buckets.first?.startsAt == moment(2023, 11, 14, 5, calendar: calendar))
    #expect(buckets.first(where: { $0.clockHour == 9 })?.focusedSeconds == 3_000)
    #expect(buckets.first(where: { $0.clockHour == 14 })?.focusedSeconds == 1_800)
    #expect(buckets.first(where: { $0.clockHour == 1 })?.focusedSeconds == 2_400)
    let total = buckets.reduce(0) { $0 + $1.focusedSeconds }
    #expect(total == 120 * 60)
}

@Test func hourlyTotalsFollowFourOClockBoundary() {
    let calendar = utcCalendar()
    let day = moment(2023, 11, 14, 0, calendar: calendar)
    let areaID = UUID()
    let sessions = [
        session(areaID: areaID, startingAt: moment(2023, 11, 14, 9, calendar: calendar), minutes: 50),
        // 03:30 is before the 04:00 rollover, so it still belongs to the 14th
        // and lands in the last bucket of the series.
        session(areaID: areaID, startingAt: moment(2023, 11, 15, 3, 30, calendar: calendar), minutes: 30),
        // 04:00 sharp rolls over to the 15th and must not leak in.
        session(areaID: areaID, startingAt: moment(2023, 11, 15, 4, calendar: calendar), minutes: 20),
    ]

    let buckets = FocusStatistics.hourlyTotals(
        on: day,
        from: sessions,
        dayStartHour: 4,
        calendar: calendar
    )

    #expect(Array(buckets.map(\.clockHour).prefix(3)) == [4, 5, 6])
    #expect(buckets.map(\.clockHour).last == 3)
    #expect(buckets.last?.startsAt == moment(2023, 11, 15, 3, calendar: calendar))
    #expect(buckets.first(where: { $0.clockHour == 3 })?.focusedSeconds == 1_800)
}

@Test func jsonStoreRoundTrip() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let file = folder.appendingPathComponent("data.json")
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = JSONAppDataStore(fileURL: file)
    let area = FocusArea(name: "科研", colorHex: "#BF5AF2")
    let value = AppData(areas: [area], selectedAreaID: area.id, dayStartHour: 4)
    try store.save(value)

    let loaded = try store.load()
    #expect(loaded.areas.count == 1)
    #expect(loaded.areas.first?.id == area.id)
    #expect(loaded.areas.first?.name == "科研")
    #expect(loaded.selectedAreaID == area.id)
    #expect(loaded.dayStartHour == 4)
    #expect(abs((loaded.areas.first?.createdAt.timeIntervalSince1970 ?? 0) - area.createdAt.timeIntervalSince1970) < 0.001)
}

@Test func legacyDataWithoutBoundaryStillLoads() throws {
    let legacy = Data(#"{"areas":[],"sessions":[],"focusMinutes":40,"restMinutes":5}"#.utf8)
    let decoded = try JSONDecoder().decode(AppData.self, from: legacy)
    #expect(decoded.dayStartHour == DayBoundary.defaultStartHour)
    #expect(decoded.focusMinutes == 40)
    #expect(decoded.restMinutes == 5)

    let outOfRange = Data(#"{"dayStartHour":99}"#.utf8)
    #expect(try JSONDecoder().decode(AppData.self, from: outOfRange).dayStartHour == 23)
}

@Test func legacyFocusSessionHasUnknownRestAfterDecoding() throws {
    let original = session(areaID: UUID(), startingAt: Date(), minutes: 50)
    let encoded = try JSONEncoder().encode(original)
    let decoded = try JSONDecoder().decode(FocusSession.self, from: encoded)
    #expect(decoded.restedSeconds == nil)

    var withRest = original
    withRest.restedSeconds = 10 * 60
    let roundTrip = try JSONDecoder().decode(FocusSession.self, from: JSONEncoder().encode(withRest))
    #expect(roundTrip.restedSeconds == 600.0)
}

@Test func timedSegmentsSurvivePersistence() throws {
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    let segment = TimedSegment(startedAt: start, endedAt: start.addingTimeInterval(600))
    var record = session(areaID: UUID(), startingAt: start, minutes: 10)
    record.focusSegments = [segment]
    record.restSegments = [TimedSegment(
        startedAt: segment.endedAt,
        endedAt: segment.endedAt.addingTimeInterval(120)
    )]
    let restored = try JSONDecoder().decode(FocusSession.self, from: JSONEncoder().encode(record))
    #expect(restored.focusSegments == record.focusSegments)
    #expect(restored.restSegments == record.restSegments)

    let active = ActiveRun(
        phase: .focusPaused,
        areaID: record.areaID,
        areaName: record.areaName,
        areaColorHex: record.areaColorHex,
        sessionStartedAt: start,
        segmentStartedAt: start,
        targetEndAt: segment.endedAt,
        plannedFocusSeconds: 3000,
        restSeconds: 600,
        focusSegments: [segment]
    )
    let restoredRun = try JSONDecoder().decode(ActiveRun.self, from: JSONEncoder().encode(active))
    #expect(restoredRun.focusSegments == [segment])
}
