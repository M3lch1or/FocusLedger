import Foundation
import Testing
@testable import FocusLedgerCore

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

private final class BlockingStore: AppDataStoring, @unchecked Sendable {
    let started = DispatchSemaphore(value: 0)
    let resume = DispatchSemaphore(value: 0)
    private let recording = RecordingStore()
    var snapshots: [AppData] { recording.snapshots }
    func load() throws -> AppData { AppData() }
    func save(_ data: AppData) throws {
        if data.focusMinutes == 1 {
            started.signal()
            _ = resume.wait(timeout: .now() + 5)
        }
        try recording.save(data)
    }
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
