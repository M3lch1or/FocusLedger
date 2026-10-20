import FocusLedgerCore
import Foundation
import Testing
@testable import FocusLedger

@Test @MainActor func customColorGroupLifecycleKeepsAppliedColorsAndHistory() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json"))
    let model = AppModel(store: store)
    let group = ColorGroupCard(name: " 自定义 ", primaryHex: "#abc", supportingHexes: ["#123", "#456", "#789"])
    model.saveColorGroup(group)
    let saved = try #require(model.colorGroups.first { $0.id == group.id })
    #expect(saved.primaryHex == "#AABBCC")
    #expect(saved.name == "自定义")
    model.addArea(name: "测试", colorHex: saved.primaryHex, initialProjects: ["甲", "乙"])
    let area = try #require(model.areas.first)
    #expect(area.projects.map(\.colorHex) == ["#112233", "#445566"])
    let project = try #require(model.addProject(toAreaID: area.id, name: "丙"))
    #expect(project.colorHex == "#778899")
    let now = Date()
    model.addManualSession(area: area, project: project, startedAt: now.addingTimeInterval(-600), endedAt: now)
    let history = model.sessions
    let appliedAreas = model.areas
    model.flushPendingSaves()
    let persistedBefore = try store.load()
    var edited = saved
    edited.name = "更名"
    edited.primaryHex = "#EAB308"
    edited.supportingHexes = ["#FF0000"]
    model.saveColorGroup(edited)
    #expect(model.colorGroups.filter { $0.id == saved.id }.count == 1)
    #expect(model.colorGroups.first { $0.id == saved.id }?.name == "更名")
    #expect(model.sessions == history)
    #expect(model.areas == appliedAreas)
    model.flushPendingSaves()
    let reloaded = AppModel(store: store)
    #expect(reloaded.colorGroups == model.colorGroups)
    reloaded.deleteColorGroup(edited)
    #expect(!reloaded.colorGroups.contains { $0.id == edited.id })
    #expect(reloaded.sessions == persistedBefore.sessions)
    #expect(reloaded.areas == persistedBefore.areas)
    reloaded.flushPendingSaves()
    #expect(try store.load().colorGroups == reloaded.colorGroups)
}
