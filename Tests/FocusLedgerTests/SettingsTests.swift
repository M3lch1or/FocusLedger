import FocusLedgerCore
import Foundation
import Testing
@testable import FocusLedger

@Test @MainActor func focusPresetsSortLoadedValuesAndNewAdditions() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json"))
    try store.save(AppData(focusMinutePresets: [90, 25, 60, 45, 50]))
    let model = AppModel(store: store)
    #expect(model.focusMinutePresets == [25, 45, 50, 60, 90])
    model.addFocusPreset(35)
    model.addFocusPreset(10)
    model.addFocusPreset(120)
    model.addFocusPreset(35)
    let expected = [10, 25, 35, 45, 50, 60, 90, 120]
    #expect(model.focusMinutePresets == expected)
    model.flushPendingSaves()
    #expect(try store.load().focusMinutePresets == expected)
    #expect(AppModel(store: store).focusMinutePresets == expected)
}

@Test @MainActor func dayStartSettingRecalculatesStatisticsAndSurvivesReload() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json"))
    let calendar = Calendar.current
    let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 9, day: 20)))
    let start = try #require(calendar.date(byAdding: .hour, value: 3, to: day))
    let area = FocusArea(name: "学习", colorHex: "#0A84FF")
    let session = FocusSession(
        areaID: area.id, areaName: area.name, areaColorHex: area.colorHex,
        startedAt: start, endedAt: start.addingTimeInterval(600),
        focusedSeconds: 600, plannedSeconds: 600, completed: true
    )
    #expect(AppData().dayStartHour == 4)
    try store.save(AppData(areas: [area], sessions: [session], dayStartHour: 4))
    let model = AppModel(store: store)
    model.statisticsDate = day
    func cachedTotal() -> TimeInterval {
        model.cachedStatistics(for: "test.daily.total") { model.dailyTotal(on: day) }
    }
    #expect(cachedTotal() == 0)
    model.dayStartHour = 0
    #expect(cachedTotal() == 600)
    #expect(model.statisticsDate == day)
    model.flushPendingSaves()
    let reloaded = AppModel(store: store)
    #expect(reloaded.dayStartHour == 0)
    #expect(reloaded.dailyTotal(on: day) == 600)
    #expect(reloaded.sessions == [session])

    model.dayStartHour = 99
    #expect(model.dayStartHour == 23)
    model.dayStartHour = -1
    #expect(model.dayStartHour == 0)
    model.flushPendingSaves()
}
