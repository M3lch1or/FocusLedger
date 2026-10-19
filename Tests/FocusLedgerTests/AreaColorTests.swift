import FocusLedgerCore
import Foundation
import Testing
@testable import FocusLedger

@Test @MainActor func areaColorsStayConsistentAcrossHistoryCacheTimerAndReload() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json"))
    let project = FocusProject(name: "Project", colorHex: "#00FFFF")
    let area = FocusArea(name: "Area", colorHex: "#FF9900", projects: [project])
    let other = FocusArea(name: "Other", colorHex: "#0000FF")
    let deletedAreaID = UUID()
    let start = Date(timeIntervalSince1970: 1_792_411_200)
    let records = [area.id, other.id, deletedAreaID].map { id in
        FocusSession(areaID: id, areaName: "record", areaColorHex: "#123456",
                     projectID: id == area.id ? project.id : nil,
                     projectName: id == area.id ? project.name : nil,
                     projectColorHex: id == area.id ? project.colorHex : nil,
                     startedAt: start, endedAt: start.addingTimeInterval(600),
                     focusedSeconds: 600, plannedSeconds: 600, completed: true, restedSeconds: 60)
    }
    let run = ActiveRun(phase: .focusPaused, areaID: area.id, areaName: area.name,
                        areaColorHex: "#123456", projectID: project.id, projectName: project.name,
                        projectColorHex: project.colorHex, sessionStartedAt: start,
                        segmentStartedAt: start, targetEndAt: start.addingTimeInterval(600),
                        pausedRemainingSeconds: 300, plannedFocusSeconds: 600, restSeconds: 60)
    try store.save(AppData(areas: [area, other], sessions: records, activeRun: run))
    let model = AppModel(store: store)
    // Repair mismatches caused by the old implementation when loading data.
    #expect(model.sessions[0].areaColorHex == area.colorHex)
    #expect(model.sessions[1].areaColorHex == other.colorHex)
    #expect(model.sessions[2].areaColorHex == "#123456")
    #expect(model.activeRun?.areaColorHex == area.colorHex)

    func summaries() -> [AreaSummary] {
        model.cachedStatistics(for: "test.area.colors") {
            FocusStatistics.summaries(fromDaySessions: model.sessions)
        }
    }
    #expect(summaries().first { $0.areaID == area.id }?.colorHex == area.colorHex)
    let newColor = "#00FF00"
    model.updateArea(model.areas[0], name: area.name, colorHex: newColor)
    #expect(model.sessions[0].areaColorHex == newColor)
    #expect(model.sessions[1].areaColorHex == other.colorHex)
    #expect(model.sessions[2].areaColorHex == "#123456")
    #expect(model.activeRun?.areaColorHex == newColor)
    #expect(model.activeRun?.pausedRemainingSeconds == 300)
    #expect(summaries().first { $0.areaID == area.id }?.colorHex == newColor)
    let overview = FocusStatistics.workSummaries(fromDaySessions: model.sessions)
    #expect(overview.contains { $0.colorHex == newColor && $0.seconds == 600 })
    let detail = FocusStatistics.areaDetailSummaries(fromDaySessions: model.sessions, areas: model.areas)
    #expect(detail.first { $0.areaID == area.id }?.colorHex == newColor)
    let projectSummary = FocusStatistics.projectWorkSummaries(fromDaySessions: model.sessions, areas: model.areas)
    #expect(projectSummary.first { $0.id == project.id.uuidString }?.colorHex == project.colorHex)
    let blocks = FocusStatistics.workMinuteBlocks(fromDaySessions: model.sessions, on: start, dayStartHour: 0)
    #expect(blocks.contains { $0.categoryID.contains(area.id.uuidString) && $0.colorHex == newColor })
    #expect(model.sessions.map(\.id) == records.map(\.id))
    #expect(FocusStatistics.workTotal(fromDaySessions: model.sessions) == 1980)
    model.flushPendingSaves()
    let persisted = try store.load()
    #expect(persisted.sessions == model.sessions)
    #expect(persisted.activeRun?.areaColorHex == newColor)
    #expect(persisted.sessions[0].projectColorHex == project.colorHex)
}
