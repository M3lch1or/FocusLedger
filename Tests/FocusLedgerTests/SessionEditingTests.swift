import FocusLedgerCore
import Foundation
import Testing
@testable import FocusLedger

@Test(arguments: [false, true]) @MainActor
func updateSessionAreaRecalculatesSummaries(withProject: Bool) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json"))
    let calendar = Calendar.current
    let day = try #require(calendar.date(from: DateComponents(year: 2023, month: 11, day: 14)))
    let project = withProject ? FocusProject(name: "文章", colorHex: "#FF9F0A") : nil
    let areaA = FocusArea(name: "算法", colorHex: "#0A84FF", projects: [FocusProject(name: "算法题")])
    let areaB = FocusArea(name: "写作", colorHex: "#34C759", projects: project.map { [$0] } ?? [])
    let sessions = [areaA, areaB].enumerated().map { index, area in
        let start = calendar.date(byAdding: .hour, value: 10 + index, to: day)!
        let seconds = index == 0 ? 1800.0 : 1200.0
        return FocusSession(
            areaID: area.id, areaName: area.name, areaColorHex: area.colorHex,
            projectID: area.projects.first?.id, projectName: area.projects.first?.name,
            projectColorHex: area.projects.first?.colorHex,
            startedAt: start, endedAt: start.addingTimeInterval(seconds),
            focusedSeconds: seconds, plannedSeconds: seconds, completed: true
        )
    }
    try store.save(AppData(areas: [areaA, areaB], sessions: sessions, dayStartHour: 5))
    let model = AppModel(store: store, systemEffectsEnabled: false)
    func summaries() -> [WorkCategorySummary] {
        model.cachedStatistics(for: "test.session.edit.summaries") {
            FocusStatistics.workSummaries(fromDaySessions: model.dailySessions(on: day))
        }
    }
    #expect(summaries().count == 2)

    model.updateSessionArea(sessionID: sessions[0].id, to: areaB, project: project)

    #expect(summaries().count == 1)
    #expect(summaries().first?.name == areaB.name)
    #expect(summaries().first?.colorHex == areaB.colorHex)
    #expect(summaries().first?.seconds == 3000)
    #expect(model.sessions[0].areaID == areaB.id)
    #expect(model.sessions[0].projectID == project?.id)
    #expect(model.sessions[0].projectName == project?.name)
    #expect(model.sessions[0].projectColorHex == project?.colorHex)
    #expect(model.sessions[1] == sessions[1])
    let areaSummaries = FocusStatistics.summaries(fromDaySessions: model.dailySessions(on: day))
    #expect(areaSummaries.count == 1)
    #expect(areaSummaries.first?.areaID == areaB.id)
    model.flushPendingSaves()
    #expect(try store.load().sessions == model.sessions)
}

@Test(arguments: [false, true]) @MainActor
func manuallyBackfilledSessionIntegratesWithStatisticsAndMinuteBlocks(withProject: Bool) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json"))
    let calendar = Calendar.current
    let start = try #require(calendar.date(from: DateComponents(year: 2023, month: 11, day: 14, hour: 14, minute: 15)))
    let end = start.addingTimeInterval(45 * 60)
    let day = calendar.startOfDay(for: start)
    let project = withProject ? FocusProject(name: "读书", colorHex: "#30D158") : nil
    let area = FocusArea(name: "深度阅读", colorHex: "#FF9F0A", projects: project.map { [$0] } ?? [])
    try store.save(AppData(areas: [area], dayStartHour: 5))
    let model = AppModel(store: store, systemEffectsEnabled: false)
    func total() -> TimeInterval {
        model.cachedStatistics(for: "test.manual.session.total") { model.dailyTotal(on: day) }
    }
    #expect(total() == 0)

    let record = try #require(model.addManualSession(area: area, project: project, startedAt: start, endedAt: end))

    #expect(model.dailySessions(on: day) == [record])
    #expect(total() == 45 * 60)
    #expect(model.statisticsDate == day)
    #expect(record.projectID == project?.id)
    #expect(record.projectName == project?.name)
    #expect(record.projectColorHex == project?.colorHex)
    #expect(record.completed)
    #expect(record.plannedSeconds == 45 * 60)
    #expect(record.restedSeconds == 0)
    #expect(record.focusSegments == [TimedSegment(startedAt: start, endedAt: end)])
    #expect(record.restSegments == [])
    let blocks = FocusStatistics.workMinuteBlocks(
        fromDaySessions: model.dailySessions(on: day), on: day, dayStartHour: model.dayStartHour, calendar: calendar
    )
    #expect(blocks.count == 1)
    #expect(blocks.first?.minuteStart == 15)
    #expect(blocks.first?.minuteEnd == 60)
    #expect(blocks.first?.colorHex == area.colorHex)
    model.flushPendingSaves()
    #expect(try store.load().sessions == [record])
}
