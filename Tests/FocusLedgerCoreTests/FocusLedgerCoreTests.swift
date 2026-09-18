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

@Test func dailyTotalsGroupByLedgerDay() {
    let calendar = utcCalendar()
    let areaID = UUID()
    let sessions = [
        session(areaID: areaID, startingAt: moment(2023, 11, 14, 22, calendar: calendar), minutes: 50),
        // Past midnight but before the 05:00 rollover: same ledger day.
        session(areaID: areaID, startingAt: moment(2023, 11, 15, 1, calendar: calendar), minutes: 30),
        session(areaID: areaID, startingAt: moment(2023, 11, 15, 9, calendar: calendar), minutes: 40),
    ]

    let totals = FocusStatistics.dailyTotals(from: sessions, dayStartHour: 5, calendar: calendar)

    #expect(totals.count == 2)
    #expect(totals[moment(2023, 11, 14, 0, calendar: calendar)] == 4_800)
    #expect(totals[moment(2023, 11, 15, 0, calendar: calendar)] == 2_400)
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
