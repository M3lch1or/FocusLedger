import Foundation
import Testing
@testable import FocusLedgerCore

@Test func ledgerDayAndAllStatisticsAgreeAcrossDaylightSaving() throws {
    let transitions = [("America/New_York", 3, 8), ("America/New_York", 11, 1),
                       ("Europe/Berlin", 3, 29), ("Europe/Berlin", 10, 25),
                       ("Australia/Lord_Howe", 4, 5), ("Australia/Lord_Howe", 10, 4)]
    for (zone, month, day) in transitions {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        let label = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
        let previous = try #require(calendar.date(byAdding: .day, value: -1, to: label))
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 4, minute: 30)))
        let record = FocusSession(areaID: UUID(), areaName: "DST", areaColorHex: "#000000",
                                  startedAt: start, endedAt: start.addingTimeInterval(600),
                                  focusedSeconds: 600, plannedSeconds: 600, completed: true)
        #expect(FocusStatistics.ledgerDay(of: start, dayStartHour: 4, calendar: calendar) == label, "\(zone), \(month)/\(day)")
        #expect(FocusStatistics.sessions(on: label, from: [record], dayStartHour: 4, calendar: calendar) == [record])
        #expect(FocusStatistics.sessions(on: previous, from: [record], dayStartHour: 4, calendar: calendar).isEmpty)
        let window = FocusStatistics.interval(ofLedgerDay: label, dayStartHour: 4, calendar: calendar)
        let priorWindow = FocusStatistics.interval(ofLedgerDay: previous, dayStartHour: 4, calendar: calendar)
        #expect(window.start == priorWindow.end)
        #expect(calendar.component(.hour, from: window.start) == 4)
        #expect(calendar.component(.hour, from: window.end) == 4)
        #expect(FocusStatistics.currentWeekWorkSummary(from: [record], dayStartHour: 4, today: start, calendar: calendar).totalWorkSeconds == 600)
        #expect(FocusStatistics.currentMonthWorkSummary(from: [record], dayStartHour: 4, today: start, calendar: calendar).totalWorkSeconds == 600)
        let heatmap = FocusStatistics.calendarYearHeatmapData(from: [record], year: 2026, dayStartHour: 4, today: start, calendar: calendar)
        #expect(heatmap.weeks.flatMap(\.days).first { $0.date == label }?.totalWorkSeconds == 600)
        let boundary = window.start
        #expect(FocusStatistics.ledgerDay(of: boundary, dayStartHour: 4, calendar: calendar) == label)
        #expect(FocusStatistics.ledgerDay(of: boundary.addingTimeInterval(-1), dayStartHour: 4, calendar: calendar) == previous)
    }
}

@Test func missingAndRepeatedBoundaryHoursHaveOneConsistentCutover() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let spring = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 8)))
    let springWindow = FocusStatistics.interval(ofLedgerDay: spring, dayStartHour: 2, calendar: calendar)
    #expect(calendar.component(.hour, from: springWindow.start) == 3)
    #expect(FocusStatistics.ledgerDay(of: springWindow.start, dayStartHour: 2, calendar: calendar) == spring)
    let fall = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
    let firstOne = try #require(ISO8601DateFormatter().date(from: "2026-11-01T01:00:00-04:00"))
    let secondOne = try #require(ISO8601DateFormatter().date(from: "2026-11-01T01:00:00-05:00"))
    let fallWindow = FocusStatistics.interval(ofLedgerDay: fall, dayStartHour: 1, calendar: calendar)
    #expect(fallWindow.start == firstOne)
    #expect(FocusStatistics.ledgerDay(of: secondOne, dayStartHour: 1, calendar: calendar) == fall)
}

@Test func hourlyBucketsCoverBothShortAndLongLedgerDays() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    for (month, day, hours) in [(3, 7, 23), (10, 31, 25)] {
        let label = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
        let window = FocusStatistics.interval(ofLedgerDay: label, dayStartHour: 4, calendar: calendar)
        let buckets = FocusStatistics.hourlyTotals(fromDaySessions: [], on: label, dayStartHour: 4, calendar: calendar)
        #expect(window.duration == Double(hours) * 3600)
        #expect(buckets.last?.clockHour == 3)
        #expect(buckets.allSatisfy { $0.startsAt >= window.start && $0.startsAt < window.end })
        #expect(Set(buckets.map(\.id)).count == buckets.count)
    }
}

@Test func hourlyBucketsStayOnClockHoursAfterHalfHourDaylightSaving() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Australia/Lord_Howe"))
    for (month, day, minuteAtTwo) in [(4, 4, 0), (10, 3, 30)] {
        let label = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
        let buckets = FocusStatistics.hourlyTotals(fromDaySessions: [], on: label, dayStartHour: 4, calendar: calendar)
        let two = try #require(buckets.first { $0.clockHour == 2 })
        let three = try #require(buckets.first { $0.clockHour == 3 })
        #expect(calendar.component(.minute, from: two.startsAt) == minuteAtTwo)
        #expect(calendar.component(.minute, from: three.startsAt) == 0)
        #expect(buckets.last?.clockHour == 3)
    }
}
