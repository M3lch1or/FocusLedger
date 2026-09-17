import Foundation
import Testing
@testable import FocusLedgerCore

@Test func durationFormatting() {
    #expect(DurationText.timer(5) == "00:05")
    #expect(DurationText.timer(65) == "01:05")
    #expect(DurationText.timer(3_665) == "1:01:05")
    #expect(DurationText.readable(5_400) == "1 小时 30 分钟")
}

@Test func dailyStatisticsGroupByArea() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let day = Date(timeIntervalSince1970: 1_700_000_000)
    let areaID = UUID()
    let sessions = [
        FocusSession(
            areaID: areaID,
            areaName: "算法",
            areaColorHex: "#0A84FF",
            startedAt: day,
            endedAt: day.addingTimeInterval(1_800),
            focusedSeconds: 1_800,
            plannedSeconds: 3_000,
            completed: false
        ),
        FocusSession(
            areaID: areaID,
            areaName: "算法",
            areaColorHex: "#0A84FF",
            startedAt: day.addingTimeInterval(3_600),
            endedAt: day.addingTimeInterval(6_600),
            focusedSeconds: 3_000,
            plannedSeconds: 3_000,
            completed: true
        ),
    ]

    let summaries = FocusStatistics.summaries(on: day, from: sessions, calendar: calendar)
    #expect(summaries.count == 1)
    #expect(summaries.first?.focusedSeconds == 4_800)
    #expect(FocusStatistics.total(on: day, from: sessions, calendar: calendar) == 4_800)
}

@Test func jsonStoreRoundTrip() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let file = folder.appendingPathComponent("data.json")
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = JSONAppDataStore(fileURL: file)
    let area = FocusArea(name: "科研", colorHex: "#BF5AF2")
    let value = AppData(areas: [area], selectedAreaID: area.id)
    try store.save(value)

    let loaded = try store.load()
    #expect(loaded.areas.count == 1)
    #expect(loaded.areas.first?.id == area.id)
    #expect(loaded.areas.first?.name == "科研")
    #expect(loaded.selectedAreaID == area.id)
    #expect(abs((loaded.areas.first?.createdAt.timeIntervalSince1970 ?? 0) - area.createdAt.timeIntervalSince1970) < 0.001)
}
