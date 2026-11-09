import Foundation
import Testing
@testable import FocusLedgerCore

// FOCUSLEDGER_BENCHMARK=1 swift test -c release --filter weeklyStatisticsBenchmark
@Test(.enabled(if: ProcessInfo.processInfo.environment["FOCUSLEDGER_BENCHMARK"] == "1"))
func weeklyStatisticsBenchmark() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    let start = calendar.date(from: DateComponents(year: 2020, month: 1, day: 1))!
    let areaID = UUID()
    let sessions = (0..<50_000).map { index in
        let date = start.addingTimeInterval(Double(index) * 3600)
        return FocusSession(areaID: areaID, areaName: "benchmark", areaColorHex: "#000000",
                            startedAt: date, endedAt: date.addingTimeInterval(1500),
                            focusedSeconds: 1500, plannedSeconds: 1500, completed: true,
                            restedSeconds: 300)
    }
    let today = sessions.last!.startedAt
    var timings: [Double] = []
    for _ in 0..<7 {
        let start = ContinuousClock.now
        let summary = FocusStatistics.currentWeekWorkSummary(
            from: sessions, dayStartHour: 4, today: today, calendar: calendar
        )
        let duration = start.duration(to: .now).components
        timings.append(Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15)
        #expect(summary.totalWorkSeconds > 0)
    }
    print("Weekly statistics / 50,000 sessions / median ms: \(timings.sorted()[3])")
}

@Test func weeklyRangePrefilterPreservesLedgerDaysAcrossDSTAndCutoffs() {
    for zone in ["Asia/Shanghai", "America/New_York", "Europe/Berlin", "Australia/Lord_Howe"] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        for (month, day) in [(3, 8), (3, 29), (4, 5), (10, 4), (10, 25), (11, 1)] {
            let selected = calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
            let areaID = UUID()
            let sessions = (-480...480).map { index in
                let start = selected.addingTimeInterval(Double(index) * 1800)
                return FocusSession(areaID: areaID, areaName: "test", areaColorHex: "#000000",
                                    startedAt: start, endedAt: start.addingTimeInterval(300),
                                    focusedSeconds: 300, plannedSeconds: 300, completed: true,
                                    restedSeconds: index % 2 == 0 ? 60 : nil)
            }
            let weekday = (calendar.component(.weekday, from: selected) + 5) % 7
            let weekStart = calendar.date(byAdding: .day, value: -weekday, to: selected)!
            let weekLast = calendar.date(byAdding: .day, value: 6, to: weekStart)!
            for hour in [0, 4, 23] {
                for offset in [-4, 0, 10] {
                    let today = calendar.date(byAdding: .day, value: offset, to: selected)!
                    let cutoff = min(weekLast, FocusStatistics.ledgerDay(of: today, dayStartHour: hour, calendar: calendar))
                    var expected: [Date: TimeInterval] = [:]
                    for session in sessions {
                        let ledger = FocusStatistics.ledgerDay(of: session.startedAt, dayStartHour: hour, calendar: calendar)
                        if ledger >= weekStart && ledger <= cutoff {
                            expected[ledger, default: 0] += session.focusedSeconds + (session.restedSeconds ?? 0)
                        }
                    }
                    let actual = FocusStatistics.currentWeekWorkSummary(
                        from: sessions, dayStartHour: hour, containingLedgerDay: selected,
                        today: today, calendar: calendar
                    )
                    #expect(actual.totalWorkSeconds == expected.values.reduce(0, +), "\(zone), \(month)/\(day), hour \(hour), offset \(offset)")
                    #expect(actual.workingDays == expected.values.filter { $0 > 0 }.count)
                }
            }
        }
    }
}

private final class RecordingStore: AppDataStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [AppData] = []
    var snapshots: [AppData] { lock.withLock { values } }
    func load() throws -> AppData { AppData() }
    func save(_ data: AppData) throws { lock.withLock { values.append(data) } }
}

@Test func pendingEditsAreCoalescedAndFlushedOnExit() {
    let store = RecordingStore()
    let writer = CoalescingAppDataWriter(store: store, delay: 60)
    for value in 1...100 {
        writer.save(AppData(focusMinutes: value))
    }
    writer.flush()
    #expect(store.snapshots.count == 1)
    #expect(store.snapshots.last?.focusMinutes == 100)
    writer.flush()
    #expect(store.snapshots.count == 1)
}

@Test func immediateTimerSnapshotSupersedesPendingEdits() {
    let store = RecordingStore()
    let writer = CoalescingAppDataWriter(store: store, delay: 60)
    writer.save(AppData(focusMinutes: 20))
    writer.save(AppData(focusMinutes: 45), immediately: true)
    writer.flush()
    #expect(store.snapshots.count == 1)
    #expect(store.snapshots.last?.focusMinutes == 45)
}

private enum SaveFailure: Error { case temporary }

private final class BlockingStore: AppDataStoring, @unchecked Sendable {
    let started = DispatchSemaphore(value: 0)
    let resume = DispatchSemaphore(value: 0)
    private let recording = RecordingStore()
    let failsFirstSave: Bool
    init(failsFirstSave: Bool = false) { self.failsFirstSave = failsFirstSave }
    var snapshots: [AppData] { recording.snapshots }
    func load() throws -> AppData { AppData() }
    func save(_ data: AppData) throws {
        if data.focusMinutes == 1 {
            started.signal()
            _ = resume.wait(timeout: .now() + 5)
            if failsFirstSave { throw SaveFailure.temporary }
        }
        try recording.save(data)
    }
}

private final class FailOnceStore: AppDataStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var failed = false
    private let recording = RecordingStore()
    var snapshots: [AppData] { recording.snapshots }
    func load() throws -> AppData { AppData() }
    func save(_ data: AppData) throws {
        let shouldFail = lock.withLock {
            if failed { return false }
            failed = true
            return true
        }
        if shouldFail { throw SaveFailure.temporary }
        try recording.save(data)
    }
}

@Test func failedSnapshotCanBeFlushedAgain() {
    let store = FailOnceStore()
    let writer = CoalescingAppDataWriter(store: store, delay: 60)
    writer.save(AppData(focusMinutes: 99))
    #expect(!writer.flush())
    #expect(store.snapshots.isEmpty)
    #expect(writer.flush())
    #expect(store.snapshots.map(\.focusMinutes) == [99])
}

@Test func failedOlderSaveDoesNotReplaceNewerEdits() {
    let store = BlockingStore(failsFirstSave: true)
    let writer = CoalescingAppDataWriter(store: store, delay: 60)
    writer.save(AppData(focusMinutes: 1), immediately: true)
    #expect(store.started.wait(timeout: .now() + 5) == .success)
    writer.save(AppData(focusMinutes: 99))
    store.resume.signal()
    #expect(writer.flush())
    #expect(store.snapshots.map(\.focusMinutes) == [99])
}

@Test func editsDuringSlowSaveKeepTheLatestSnapshotInOrder() {
    let store = BlockingStore()
    let writer = CoalescingAppDataWriter(store: store, delay: 60)
    writer.save(AppData(focusMinutes: 1), immediately: true)
    #expect(store.started.wait(timeout: .now() + 5) == .success)
    for value in 2...100 { writer.save(AppData(focusMinutes: value)) }
    store.resume.signal()
    writer.flush()
    #expect(store.snapshots.map(\.focusMinutes) == [1, 100])
}

@Test func monthIntervalMatchesLedgerDayFilteringAcrossTimeZones() {
    for zone in ["Asia/Shanghai", "America/New_York", "Europe/Berlin", "Australia/Lord_Howe"] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        for month in [1, 3, 4, 10, 11, 12] {
            let day = calendar.date(from: DateComponents(year: 2026, month: month, day: 1))!
            let window = calendar.dateInterval(of: .month, for: day)!
            // Include both boundaries, the DST transition and out-of-month data.
            let starts = stride(from: -86400.0, through: window.duration + 86400, by: 1800).map {
                window.start.addingTimeInterval($0)
            }
            let sessions = starts.map {
                FocusSession(areaID: UUID(), areaName: "test", areaColorHex: "#000000",
                             startedAt: $0, endedAt: $0.addingTimeInterval(300),
                             focusedSeconds: 300, plannedSeconds: 300, completed: true)
            }
            for hour in [0, 5, 23] {
                let expected = sessions.filter {
                    let ledger = FocusStatistics.ledgerDay(of: $0.startedAt, dayStartHour: hour, calendar: calendar)
                    let components = calendar.dateComponents([.year, .month], from: ledger)
                    return components.year == 2026 && components.month == month
                }
                let actual = FocusStatistics.sessions(inLedgerMonthContaining: day, from: sessions,
                                                     dayStartHour: hour, calendar: calendar)
                #expect(actual.map(\.id) == expected.map(\.id), "\(zone), month \(month), boundary \(hour)")
            }
        }
    }
}
