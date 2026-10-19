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

@Test func updateSessionAreaRecalculatesSummaries() {
    let calendar = utcCalendar()
    let day = moment(2023, 11, 14, 0, calendar: calendar)
    let areaA = FocusArea(name: "算法", colorHex: "#0A84FF")
    let areaB = FocusArea(name: "写作", colorHex: "#34C759")

    var s1 = session(areaID: areaA.id, startingAt: moment(2023, 11, 14, 10, calendar: calendar), minutes: 30)
    s1.areaName = areaA.name
    s1.areaColorHex = areaA.colorHex

    var s2 = session(areaID: areaB.id, startingAt: moment(2023, 11, 14, 11, calendar: calendar), minutes: 20)
    s2.areaName = areaB.name
    s2.areaColorHex = areaB.colorHex

    var sessions = [s1, s2]
    var summaries = FocusStatistics.workSummaries(fromDaySessions: sessions)
    #expect(summaries.count == 2)

    // Reclassify s1 to areaB (simulating updateSessionArea)
    s1.areaID = areaB.id
    s1.areaName = areaB.name
    s1.areaColorHex = areaB.colorHex
    sessions[0] = s1

    summaries = FocusStatistics.workSummaries(fromDaySessions: sessions)
    #expect(summaries.count == 1)
    #expect(summaries.first?.name == "写作")
    #expect(summaries.first?.seconds == 3_000.0)

    let areaSummaries = FocusStatistics.summaries(on: day, from: sessions, dayStartHour: 5, calendar: calendar)
    #expect(areaSummaries.count == 1)
    #expect(areaSummaries.first?.areaID == areaB.id)
}

@Test func manuallyBackfilledSessionIntegratesWithStatisticsAndMinuteBlocks() {
    let calendar = utcCalendar()
    let day = moment(2023, 11, 14, 0, calendar: calendar)
    let area = FocusArea(name: "深度阅读", colorHex: "#FF9F0A")
    let start = moment(2023, 11, 14, 14, 15, calendar: calendar)
    let end = moment(2023, 11, 14, 15, 0, calendar: calendar)
    let duration = end.timeIntervalSince(start)

    let manualSession = FocusSession(
        areaID: area.id,
        areaName: area.name,
        areaColorHex: area.colorHex,
        startedAt: start,
        endedAt: end,
        focusedSeconds: duration,
        plannedSeconds: duration,
        completed: true,
        restedSeconds: 0,
        focusSegments: [TimedSegment(startedAt: start, endedAt: end)],
        restSegments: []
    )

    let sessions = [manualSession]
    let daySessions = FocusStatistics.sessions(on: day, from: sessions, dayStartHour: 5, calendar: calendar)
    #expect(daySessions.count == 1)

    let total = FocusStatistics.total(fromDaySessions: daySessions)
    #expect(total == 45 * 60)

    let blocks = FocusStatistics.workMinuteBlocks(
        fromDaySessions: daySessions,
        on: day,
        dayStartHour: 5,
        calendar: calendar
    )
    #expect(blocks.count == 1)
    #expect(blocks.first?.minuteStart == 15.0)
    #expect(blocks.first?.minuteEnd == 60.0)
    #expect(blocks.first?.colorHex == "#FF9F0A")
}

@Test func areaDetailSummariesGroupByAreaAndSubProjects() {
    let calendar = utcCalendar()
    let researchArea = FocusArea(name: "科研", colorHex: "#BF5AF2")
    let p1 = FocusProject(name: "实验A")
    let p2 = FocusProject(name: "读论文")

    let s1 = FocusSession(
        areaID: researchArea.id,
        areaName: researchArea.name,
        areaColorHex: researchArea.colorHex,
        projectID: p1.id,
        projectName: p1.name,
        startedAt: moment(2023, 11, 14, 9, calendar: calendar),
        endedAt: moment(2023, 11, 14, 10, calendar: calendar),
        focusedSeconds: 3600,
        plannedSeconds: 3600,
        completed: true
    )

    let s2 = FocusSession(
        areaID: researchArea.id,
        areaName: researchArea.name,
        areaColorHex: researchArea.colorHex,
        projectID: p1.id,
        projectName: p1.name,
        startedAt: moment(2023, 11, 14, 10, 30, calendar: calendar),
        endedAt: moment(2023, 11, 14, 11, 30, calendar: calendar),
        focusedSeconds: 3600,
        plannedSeconds: 3600,
        completed: true
    )

    let s3 = FocusSession(
        areaID: researchArea.id,
        areaName: researchArea.name,
        areaColorHex: researchArea.colorHex,
        projectID: p2.id,
        projectName: p2.name,
        startedAt: moment(2023, 11, 14, 14, calendar: calendar),
        endedAt: moment(2023, 11, 14, 15, calendar: calendar),
        focusedSeconds: 3600,
        plannedSeconds: 3600,
        completed: true
    )

    let details = FocusStatistics.areaDetailSummaries(fromDaySessions: [s1, s2, s3])
    #expect(details.count == 1)
    let researchDetail = details[0]
    #expect(researchDetail.areaName == "科研")
    #expect(researchDetail.totalFocusedSeconds == 10800)
    #expect(researchDetail.projectSummaries.count == 2)
    #expect(researchDetail.projectSummaries[0].projectName == "实验A")
    #expect(researchDetail.projectSummaries[0].focusedSeconds == 7200)
    #expect(researchDetail.projectSummaries[1].projectName == "读论文")
    #expect(researchDetail.projectSummaries[1].focusedSeconds == 3600)
}

@Test func legacyAreaAndSessionJsonBackwardCompatibility() throws {
    let legacyAreaJson = """
    {
        "id": "E621E1F8-C36C-495A-93FC-0C247A3E6E5F",
        "name": "旧领域",
        "colorHex": "#0A84FF"
    }
    """
    let decoder = JSONDecoder()
    let area = try decoder.decode(FocusArea.self, from: legacyAreaJson.data(using: .utf8)!)
    #expect(area.name == "旧领域")
    #expect(area.projects.isEmpty)

    let legacySessionJson = """
    {
        "id": "11111111-2222-3333-4444-555555555555",
        "areaID": "E621E1F8-C36C-495A-93FC-0C247A3E6E5F",
        "areaName": "旧领域",
        "areaColorHex": "#0A84FF",
        "startedAt": 1700000000,
        "endedAt": 1700003600,
        "focusedSeconds": 3600,
        "plannedSeconds": 3600,
        "completed": true
    }
    """
    let session = try decoder.decode(FocusSession.self, from: legacySessionJson.data(using: .utf8)!)
    #expect(session.areaName == "旧领域")
    #expect(session.projectID == nil)
    #expect(session.projectName == nil)
}

@Test func projectColorFallbackAndEncoding() throws {
    let legacyProjectJson = """
    {
        "id": "A1B2C3D4-E5F6-7890-ABCD-EF1234567890",
        "name": "旧项目",
        "isArchived": false
    }
    """
    let decoder = JSONDecoder()
    let project = try decoder.decode(FocusProject.self, from: legacyProjectJson.data(using: .utf8)!)
    #expect(project.name == "旧项目")
    #expect(project.colorHex == "#0A84FF")

    let custom = FocusProject(name: "新项目", colorHex: "#30D158")
    let encoded = try JSONEncoder().encode(custom)
    let reloaded = try decoder.decode(FocusProject.self, from: encoded)
    #expect(reloaded.colorHex == "#30D158")

    let defaultPicked = AreaPalette.defaultProjectColor(index: 0, areaColorHex: AreaPalette.colors[0])
    #expect(defaultPicked != AreaPalette.colors[0])
}

@Test func projectWorkSummariesAndDetailedMinuteBlocks() {
    let calendar = utcCalendar()
    let day = moment(2023, 11, 14, 0, calendar: calendar)
    let p1 = FocusProject(name: "实验V", colorHex: "#30D158")
    let p2 = FocusProject(name: "机器人O", colorHex: "#64D2FF")
    let area = FocusArea(name: "科研", colorHex: "#BF5AF2", projects: [p1, p2])

    let s1 = FocusSession(
        areaID: area.id,
        areaName: area.name,
        areaColorHex: area.colorHex,
        projectID: p1.id,
        projectName: p1.name,
        projectColorHex: p1.colorHex,
        startedAt: moment(2023, 11, 14, 9, 0, calendar: calendar),
        endedAt: moment(2023, 11, 14, 9, 30, calendar: calendar),
        focusedSeconds: 1800,
        plannedSeconds: 1800,
        completed: true,
        restedSeconds: 300,
        focusSegments: [TimedSegment(startedAt: moment(2023, 11, 14, 9, 0, calendar: calendar), endedAt: moment(2023, 11, 14, 9, 30, calendar: calendar))],
        restSegments: [TimedSegment(startedAt: moment(2023, 11, 14, 9, 30, calendar: calendar), endedAt: moment(2023, 11, 14, 9, 35, calendar: calendar))]
    )

    let s2 = FocusSession(
        areaID: area.id,
        areaName: area.name,
        areaColorHex: area.colorHex,
        projectID: p2.id,
        projectName: p2.name,
        projectColorHex: p2.colorHex,
        startedAt: moment(2023, 11, 14, 10, 0, calendar: calendar),
        endedAt: moment(2023, 11, 14, 10, 40, calendar: calendar),
        focusedSeconds: 2400,
        plannedSeconds: 2400,
        completed: true,
        restedSeconds: 0,
        focusSegments: [TimedSegment(startedAt: moment(2023, 11, 14, 10, 0, calendar: calendar), endedAt: moment(2023, 11, 14, 10, 40, calendar: calendar))]
    )

    let sessions = [s1, s2]
    let projectSummaries = FocusStatistics.projectWorkSummaries(fromDaySessions: sessions, areas: [area])
    #expect(projectSummaries.count == 3) // 2 projects + 1 rest
    #expect(projectSummaries.first(where: { $0.name.contains("实验V") })?.colorHex == "#30D158")
    #expect(projectSummaries.first(where: { $0.name.contains("实验V") })?.seconds == 1800)
    #expect(projectSummaries.first(where: { $0.name.contains("机器人O") })?.colorHex == "#64D2FF")
    #expect(projectSummaries.first(where: { $0.name.contains("机器人O") })?.seconds == 2400)
    #expect(projectSummaries.first(where: { $0.name == "休息" })?.seconds == 300)

    // Check minute blocks in detailed mode vs overview mode
    let overviewBlocks = FocusStatistics.workMinuteBlocks(
        fromDaySessions: sessions,
        on: day,
        dayStartHour: 5,
        calendar: calendar,
        granularity: .overview,
        areas: [area]
    )
    let s1OverviewBlock = overviewBlocks.first(where: { $0.minuteStart == 0 && $0.minuteEnd == 30 })
    #expect(s1OverviewBlock?.colorHex == "#BF5AF2") // Area color
    #expect(s1OverviewBlock?.categoryID == "\(area.id.uuidString)-\(area.name)-\(area.colorHex)")

    let detailedBlocks = FocusStatistics.workMinuteBlocks(
        fromDaySessions: sessions,
        on: day,
        dayStartHour: 5,
        calendar: calendar,
        granularity: .detailed,
        areas: [area]
    )
    let s1DetailedBlock = detailedBlocks.first(where: { $0.minuteStart == 0 && $0.minuteEnd == 30 })
    #expect(s1DetailedBlock?.colorHex == "#30D158") // Project color
    #expect(s1DetailedBlock?.categoryID == p1.id.uuidString)

    let s2DetailedBlock = detailedBlocks.first(where: { $0.minuteStart == 0 && $0.minuteEnd == 40 })
    #expect(s2DetailedBlock?.colorHex == "#64D2FF")
    #expect(s2DetailedBlock?.categoryID == p2.id.uuidString)
}

@Test func appDataDurationPresetsSerialization() throws {
    let legacyJson = """
    {
        "areas": [],
        "sessions": [],
        "focusMinutes": 45,
        "restMinutes": 15
    }
    """
    let decoder = JSONDecoder()
    let loaded = try decoder.decode(AppData.self, from: legacyJson.data(using: .utf8)!)
    #expect(loaded.focusMinutePresets == [25, 45, 50, 60, 90])
    #expect(loaded.restMinutePresets == [5, 10, 15, 20])

    var customData = loaded
    customData.focusMinutePresets = [30, 45, 60, 120]
    customData.restMinutePresets = [5, 8, 12]

    let encoded = try JSONEncoder().encode(customData)
    let reloaded = try decoder.decode(AppData.self, from: encoded)
    #expect(reloaded.focusMinutePresets == [30, 45, 60, 120])
    #expect(reloaded.restMinutePresets == [5, 8, 12])
}

@Test func heatmapLevelMapping() {
    #expect(FocusStatistics.heatmapLevel(for: -10) == 0)
    #expect(FocusStatistics.heatmapLevel(for: 0) == 0)
    #expect(FocusStatistics.heatmapLevel(for: 1) == 1)
    #expect(FocusStatistics.heatmapLevel(for: 14_399) == 1)
    #expect(FocusStatistics.heatmapLevel(for: 14_400) == 2)
    #expect(FocusStatistics.heatmapLevel(for: 17_999) == 2)
    #expect(FocusStatistics.heatmapLevel(for: 18_000) == 2)
    #expect(FocusStatistics.heatmapLevel(for: 25_199) == 2)
    #expect(FocusStatistics.heatmapLevel(for: 25_200) == 3)
    #expect(FocusStatistics.heatmapLevel(for: 36_000) == 3)
}

@Test func heatmapDataGenerationAndStreaks() {
    let calendar = utcCalendar()
    let areaID = UUID()
    // Reference date: 2026-10-18 (Sunday)
    let refDate = moment(2026, 10, 18, 12, calendar: calendar)

    // Consecutive sessions on 2026-10-16, 2026-10-17, 2026-10-18
    let s1 = session(areaID: areaID, startingAt: moment(2026, 10, 16, 10, calendar: calendar), minutes: 45)
    let s2 = session(areaID: areaID, startingAt: moment(2026, 10, 17, 14, calendar: calendar), minutes: 90)
    let s3 = session(areaID: areaID, startingAt: moment(2026, 10, 18, 9, calendar: calendar), minutes: 130)

    // Earlier streak on 2026-09-01, 2026-09-02, 2026-09-03, 2026-09-04 (4 days)
    let oldSessions = (1...4).map { day in
        session(areaID: areaID, startingAt: moment(2026, 9, day, 10, calendar: calendar), minutes: 60)
    }

    let allSessions = [s1, s2, s3] + oldSessions

    let data = FocusStatistics.heatmapData(
        from: allSessions,
        endingOn: refDate,
        weeksCount: 12,
        dayStartHour: 4,
        calendar: calendar
    )

    #expect(data.weeks.count == 12)
    #expect(data.weeks.allSatisfy { $0.days.count == 7 })
    #expect(data.currentStreak == 3)
    #expect(data.longestStreak == 4)
    #expect(data.activeDays == 7)

    // Last week contains 2026-10-18 (Sunday, index 6)
    let lastWeek = data.weeks.last!
    let sundayDay = lastWeek.days[6]
    #expect(sundayDay.weekdayIndex == 6)
    #expect(sundayDay.level == 1) // 130 minutes is below 4h.
    #expect(sundayDay.totalWorkSeconds == 130 * 60)
    #expect(sundayDay.sessionCount == 1)
}

@Test func calendarYear2026HeatmapFromJanToDec() {
    let calendar = utcCalendar()
    let areaID = UUID()
    let today = moment(2026, 10, 18, 12, calendar: calendar)

    let s1 = session(areaID: areaID, startingAt: moment(2026, 1, 1, 10, calendar: calendar), minutes: 150) // 2.5h -> level 1
    let s2 = session(areaID: areaID, startingAt: moment(2026, 5, 20, 14, calendar: calendar), minutes: 300) // 5h -> level 2
    let s3 = session(areaID: areaID, startingAt: moment(2026, 10, 18, 9, calendar: calendar), minutes: 500) // 8.3h -> level 3

    let yearData = FocusStatistics.calendarYearHeatmapData(
        from: [s1, s2, s3],
        year: 2026,
        dayStartHour: 4,
        today: today,
        calendar: calendar
    )

    #expect(yearData.weeks.count == 53)
    #expect(yearData.activeDays == 3)

    // First week: 2026-01-01 is Thursday (index 3). Mon(0), Tue(1), Wed(2) must be out of year.
    let firstWeek = yearData.weeks.first!
    #expect(firstWeek.monthLabel == "1月")
    #expect(firstWeek.days[0].isOutOfYear == true) // Dec 29
    #expect(firstWeek.days[1].isOutOfYear == true) // Dec 30
    #expect(firstWeek.days[2].isOutOfYear == true) // Dec 31
    #expect(firstWeek.days[3].isOutOfYear == false) // Jan 1
    #expect(firstWeek.days[3].level == 1) // 150 minutes is below 4h.

    // Last week: 2026-12-31 is Thursday (index 3). Fri(4), Sat(5), Sun(6) must be out of year.
    let lastWeek = yearData.weeks.last!
    #expect(lastWeek.days[3].isOutOfYear == false) // Dec 31
    #expect(lastWeek.days[3].isFuture == true) // Future date relative to today (Oct 18)
    #expect(lastWeek.days[4].isOutOfYear == true) // Jan 1, 2027
    #expect(lastWeek.days[5].isOutOfYear == true)
    #expect(lastWeek.days[6].isOutOfYear == true)
}

@Test func heatmapsUseWorkTimeForTotalsLevelsAndActiveDays() {
    let calendar = utcCalendar()
    let areaID = UUID()
    let today = moment(2026, 10, 18, 12, calendar: calendar)
    // Older records have unknown rest: use their recorded focus only.
    let legacy = session(areaID: areaID, startingAt: moment(2026, 10, 16, 10, calendar: calendar), minutes: 60)
    var restOnly = session(areaID: areaID, startingAt: moment(2026, 10, 17, 10, calendar: calendar), minutes: 0)
    restOnly.restedSeconds = 20 * 60
    var beforeBoundary = session(areaID: areaID, startingAt: moment(2026, 10, 18, 3, calendar: calendar), minutes: 15)
    beforeBoundary.restedSeconds = 5 * 60
    var focusAndRest = session(areaID: areaID, startingAt: moment(2026, 10, 18, 8, calendar: calendar), minutes: 220)
    focusAndRest.restedSeconds = 20 * 60
    var zeroRest = session(areaID: areaID, startingAt: moment(2026, 10, 18, 10, calendar: calendar), minutes: 10)
    zeroRest.restedSeconds = 0
    var future = session(areaID: areaID, startingAt: moment(2026, 10, 25, 10, calendar: calendar), minutes: 600)
    future.restedSeconds = 60 * 60
    let sessions = [legacy, restOnly, beforeBoundary, focusAndRest, zeroRest, future]
    let daily = FocusStatistics.sessions(on: today, from: sessions, dayStartHour: 4, calendar: calendar)
    #expect(FocusStatistics.total(fromDaySessions: daily) == 230 * 60)
    #expect(FocusStatistics.workTotal(fromDaySessions: daily) == 250 * 60)

    let heatmaps = [
        FocusStatistics.heatmapData(from: sessions, endingOn: today, weeksCount: 2, dayStartHour: 4, calendar: calendar),
        FocusStatistics.calendarYearHeatmapData(from: sessions, year: 2026, dayStartHour: 4, today: today, calendar: calendar),
    ]
    for data in heatmaps {
        let days = data.weeks.flatMap(\.days)
        let current = days.first { $0.date == calendar.startOfDay(for: today) }!
        #expect(current.totalWorkSeconds == FocusStatistics.workTotal(fromDaySessions: daily))
        #expect(current.level == 2) // Rest lifts 230 minutes of focus over the 4h threshold.
        #expect(current.sessionCount == 2)
        let previous = days.first { $0.date == moment(2026, 10, 17, 0, calendar: calendar) }!
        #expect(previous.totalWorkSeconds == 40 * 60)
        #expect(data.totalWorkSeconds == 350 * 60)
        #expect(data.activeDays == 3)
        #expect(data.currentStreak == 3)
        #expect(data.longestStreak == 3)
    }
}

@Test func fastCurrentStreakCalculation() {
    let calendar = utcCalendar()
    let areaID = UUID()
    let today = moment(2026, 10, 18, 12, calendar: calendar)

    // Consecutive sessions on Oct 16, 17, 18
    let s1 = session(areaID: areaID, startingAt: moment(2026, 10, 16, 10, calendar: calendar), minutes: 60)
    let s2 = session(areaID: areaID, startingAt: moment(2026, 10, 17, 10, calendar: calendar), minutes: 60)
    let s3 = session(areaID: areaID, startingAt: moment(2026, 10, 18, 10, calendar: calendar), minutes: 60)

    let streak = FocusStatistics.currentStreak(
        from: [s1, s2, s3],
        dayStartHour: 4,
        today: today,
        calendar: calendar
    )
    #expect(streak == 3)

    // If today has no focus, but yesterday (Oct 17) did, streak is still maintained (2 days)
    let streakYesterday = FocusStatistics.currentStreak(
        from: [s1, s2],
        dayStartHour: 4,
        today: today,
        calendar: calendar
    )
    #expect(streakYesterday == 2)
}





@Test func monthlyWorkSummaryAveragesOnlyDaysWithPositiveWork() {
    let calendar = utcCalendar()
    let areaID = UUID()
    var first = session(areaID: areaID, startingAt: moment(2026, 10, 1, 9, calendar: calendar), minutes: 60)
    first.restedSeconds = 20 * 60
    var later = session(areaID: areaID, startingAt: moment(2026, 10, 17, 9, calendar: calendar), minutes: 100)
    later.restedSeconds = 20 * 60
    let sameDay = session(areaID: areaID, startingAt: moment(2026, 10, 1, 14, calendar: calendar), minutes: 60)
    var restOnly = session(areaID: areaID, startingAt: moment(2026, 10, 6, 9, calendar: calendar), minutes: 0)
    restOnly.restedSeconds = 40 * 60
    let zeroDay = session(areaID: areaID, startingAt: moment(2026, 10, 8, 9, calendar: calendar), minutes: 0)
    let previousMonth = session(areaID: areaID, startingAt: moment(2026, 9, 30, 9, calendar: calendar), minutes: 300)
    let futureDay = session(areaID: areaID, startingAt: moment(2026, 10, 20, 9, calendar: calendar), minutes: 300)
    let summary = FocusStatistics.currentMonthWorkSummary(
        from: [first, later, sameDay, restOnly, zeroDay, previousMonth, futureDay], dayStartHour: 5,
        today: moment(2026, 10, 19, 12, calendar: calendar), calendar: calendar
    )
    #expect(summary.totalWorkSeconds == 300 * 60)
    #expect(summary.elapsedDays == 19)
    #expect(summary.workingDays == 3)
    #expect(summary.averageDailyWorkSeconds == 100 * 60)
}

@Test func monthlyWorkSummaryUsesLedgerMonthAtYearBoundaryAndHandlesEmptyDays() {
    let calendar = utcCalendar()
    let areaID = UUID()
    var lateNight = session(areaID: areaID, startingAt: moment(2027, 1, 1, 3, calendar: calendar), minutes: 45)
    lateNight.restedSeconds = 15 * 60
    let nextMonth = session(areaID: areaID, startingAt: moment(2027, 1, 1, 6, calendar: calendar), minutes: 120)
    let summary = FocusStatistics.currentMonthWorkSummary(
        from: [lateNight, nextMonth], dayStartHour: 5,
        today: moment(2027, 1, 1, 4, calendar: calendar), calendar: calendar
    )
    #expect(summary.totalWorkSeconds == 3600)
    #expect(summary.elapsedDays == 31)
    #expect(summary.workingDays == 1)
    #expect(summary.averageDailyWorkSeconds == 3600)
    let empty = FocusStatistics.currentMonthWorkSummary(
        from: [], dayStartHour: 5, today: moment(2024, 2, 29, 12, calendar: calendar), calendar: calendar
    )
    #expect(empty.totalWorkSeconds == 0)
    #expect(empty.elapsedDays == 29)
    #expect(empty.workingDays == 0)
    #expect(empty.averageDailyWorkSeconds == 0)
}

@Test func weeklyWorkSummaryUsesMondayAndPositiveLedgerDays() {
    let calendar = utcCalendar()
    let areaID = UUID()
    let monday = session(areaID: areaID, startingAt: moment(2026, 10, 12, 9, calendar: calendar), minutes: 60)
    let sameDay = session(areaID: areaID, startingAt: moment(2026, 10, 12, 14, calendar: calendar), minutes: 30)
    var restOnly = session(areaID: areaID, startingAt: moment(2026, 10, 14, 9, calendar: calendar), minutes: 0)
    restOnly.restedSeconds = 30 * 60
    let previousWeek = session(areaID: areaID, startingAt: moment(2026, 10, 12, 3, calendar: calendar), minutes: 300)
    let futureDay = session(areaID: areaID, startingAt: moment(2026, 10, 19, 6, calendar: calendar), minutes: 300)
    let zeroDay = session(areaID: areaID, startingAt: moment(2026, 10, 16, 9, calendar: calendar), minutes: 0)
    let summary = FocusStatistics.currentWeekWorkSummary(
        from: [monday, sameDay, restOnly, previousWeek, futureDay, zeroDay], dayStartHour: 4,
        today: moment(2026, 10, 19, 3, calendar: calendar), calendar: calendar
    )
    #expect(summary.elapsedDays == 7)
    #expect(summary.workingDays == 2)
    #expect(summary.totalWorkSeconds == 120 * 60)
    #expect(summary.averageDailyWorkSeconds == 60 * 60)
    let empty = FocusStatistics.currentWeekWorkSummary(
        from: [], dayStartHour: 4, today: moment(2026, 10, 19, 6, calendar: calendar), calendar: calendar
    )
    #expect(empty.elapsedDays == 1)
    #expect(empty.workingDays == 0)
    #expect(empty.averageDailyWorkSeconds == 0)
}

@Test func selectedWeekAndMonthSummariesIncludeWholeHistoricalPeriods() {
    let calendar = utcCalendar()
    let areaID = UUID()
    let first = session(areaID: areaID, startingAt: moment(2026, 9, 30, 9, calendar: calendar), minutes: 60)
    let laterInWeek = session(areaID: areaID, startingAt: moment(2026, 10, 4, 9, calendar: calendar), minutes: 120)
    let nextWeek = session(areaID: areaID, startingAt: moment(2026, 10, 5, 9, calendar: calendar), minutes: 300)
    let selected = moment(2026, 9, 29, 0, calendar: calendar)
    let today = moment(2026, 10, 19, 12, calendar: calendar)
    let records = [first, laterInWeek, nextWeek]
    let week = FocusStatistics.currentWeekWorkSummary(
        from: records, dayStartHour: 4, containingLedgerDay: selected, today: today, calendar: calendar
    )
    #expect(week.elapsedDays == 7)
    #expect(week.workingDays == 2)
    #expect(week.averageDailyWorkSeconds == 90 * 60)
    let month = FocusStatistics.currentMonthWorkSummary(
        from: records, dayStartHour: 4, containingLedgerDay: selected, today: today, calendar: calendar
    )
    #expect(month.elapsedDays == 30)
    #expect(month.workingDays == 1)
    #expect(month.averageDailyWorkSeconds == 60 * 60)
    let currentMonth = FocusStatistics.currentMonthWorkSummary(
        from: records, dayStartHour: 4, containingLedgerDay: moment(2026, 10, 1, 0, calendar: calendar),
        today: today, calendar: calendar
    )
    #expect(currentMonth.elapsedDays == 19)
    #expect(currentMonth.workingDays == 2)
    #expect(currentMonth.averageDailyWorkSeconds == 210 * 60)
}
