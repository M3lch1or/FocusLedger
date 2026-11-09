import Combine
import FocusLedgerCore
import Foundation
import Testing
@testable import FocusLedger

private struct RuntimeFixtureStore: AppDataStoring {
    let data: AppData
    func load() throws -> AppData { data }
    func save(_ data: AppData) throws {}
}

@Test(arguments: [TimerPhase.idle, .focusing, .focusPaused, .awaitingFocusDecision,
                  .resting, .restPaused, .awaitingRestDecision])
@MainActor func clockOnlyRunsForLivePhasesAfterLoading(phase: TimerPhase) {
    let area = FocusArea(name: "area", colorHex: "#000000")
    let now = Date()
    let run = ActiveRun(phase: phase, areaID: area.id, areaName: area.name,
                        areaColorHex: area.colorHex, sessionStartedAt: now,
                        segmentStartedAt: now, targetEndAt: now.addingTimeInterval(600),
                        plannedFocusSeconds: 600, restSeconds: 60)
    let model = AppModel(store: RuntimeFixtureStore(data: AppData(areas: [area], activeRun: run)),
                         systemEffectsEnabled: false)
    defer { model.clock.setRunning(false) }
    #expect(model.clock.isRunning == (phase == .focusing || phase == .resting))
}

@Test @MainActor func clockStopsAndRestartsAcrossFocusAndRestTransitions() {
    let area = FocusArea(name: "area", colorHex: "#000000", projects: [FocusProject(name: "project")])
    let model = AppModel(store: RuntimeFixtureStore(data: AppData(areas: [area])), systemEffectsEnabled: false)
    #expect(!model.clock.isRunning)
    model.startFocus()
    #expect(model.clock.isRunning)
    model.pause()
    #expect(!model.clock.isRunning)
    model.resume()
    #expect(model.clock.isRunning)
    model.interruptCurrentPhase()
    #expect(model.phase == .resting)
    #expect(model.clock.isRunning)
    model.pause()
    #expect(!model.clock.isRunning)
    model.resume()
    #expect(model.clock.isRunning)
    model.interruptCurrentPhase()
    #expect(!model.clock.isRunning)
    model.continueRest(minutes: 1)
    #expect(model.clock.isRunning)
    model.interruptCurrentPhase()
    #expect(!model.clock.isRunning)
    model.finishRest()
    #expect(!model.clock.isRunning)
    model.flushPendingSaves()
}

@Test @MainActor func liveClockRecoversExpiryAndStopsTicking() async throws {
    let area = FocusArea(name: "area", colorHex: "#000000")
    let now = Date()
    let run = ActiveRun(phase: .focusing, areaID: area.id, areaName: area.name,
                        areaColorHex: area.colorHex, sessionStartedAt: now,
                        segmentStartedAt: now, targetEndAt: now.addingTimeInterval(0.05),
                        plannedFocusSeconds: 0.05, restSeconds: 60)
    let model = AppModel(store: RuntimeFixtureStore(data: AppData(areas: [area], activeRun: run)),
                         systemEffectsEnabled: false)
    defer { model.clock.setRunning(false) }
    try await Task.sleep(for: .seconds(2.5))
    #expect(model.phase == .awaitingFocusDecision)
    #expect(!model.clock.isRunning)
    #expect(abs(model.currentFocusedSeconds - 0.05) < 0.001)
    model.flushPendingSaves()
}

@Test @MainActor func statisticsCacheSurvivesTimerConfigurationAndInvalidatesWhenHistoryChanges() {
    let area = FocusArea(name: "area", colorHex: "#000000", projects: [FocusProject(name: "project")])
    let other = FocusArea(name: "other", colorHex: "#FFFFFF", projects: [FocusProject(name: "other")])
    let model = AppModel(store: RuntimeFixtureStore(data: AppData(areas: [area, other])), systemEffectsEnabled: false)
    var computations = 0
    func count() -> Int {
        model.cachedStatistics(for: "test.history.count") {
            computations += 1
            return model.sessions.count
        }
    }
    #expect(count() == 0)
    model.focusMinutes = 25
    model.restMinutes = 5
    model.focusMinutePresets = [25, 50]
    model.restMinutePresets = [5, 10]
    model.extraFocusMinutePresets = [5, 15]
    model.selectedAreaID = other.id
    model.selectedProjectID = nil
    model.selectedProjectID = other.projects[0].id
    let group = ColorGroupCard.defaults[0]
    model.deleteColorGroup(group)
    model.saveColorGroup(group)
    #expect(count() == 0)
    #expect(computations == 1)
    model.startFocus()
    #expect(count() == 0)
    model.pause()
    #expect(count() == 0)
    model.resume()
    #expect(count() == 0)
    #expect(computations == 1)
    model.stopFocusWithoutRest()
    #expect(count() == 1)
    #expect(computations == 2)
    model.dayStartHour = (model.dayStartHour + 1) % 24
    #expect(count() == 1)
    #expect(computations == 3)
    model.flushPendingSaves()
}

@Test(arguments: [false, true]) @MainActor
func projectEditsPublishHistoryOnceAndPreserveOtherRecords(rename: Bool) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json"))
    let project = FocusProject(name: "project", colorHex: "#000000")
    let area = FocusArea(name: "area", colorHex: "#FFFFFF", projects: [project])
    let now = Date(timeIntervalSince1970: 1_792_411_200)
    let sessions = (0..<500).map { index in
        FocusSession(areaID: area.id, areaName: area.name, areaColorHex: area.colorHex,
                     projectID: index % 2 == 0 ? project.id : nil,
                     projectName: index % 2 == 0 ? project.name : nil,
                     projectColorHex: index % 2 == 0 ? project.colorHex : nil,
                     startedAt: now, endedAt: now.addingTimeInterval(60),
                     focusedSeconds: 60, plannedSeconds: 60, completed: true)
    }
    try store.save(AppData(areas: [area], sessions: sessions))
    let model = AppModel(store: store, systemEffectsEnabled: false)
    var notifications = 0
    let subscription = model.objectWillChange.sink { notifications += 1 }
    func edit() {
        if rename {
            model.renameProject(inAreaID: area.id, projectID: project.id, newName: "renamed")
        } else {
            model.updateProjectColor(inAreaID: area.id, projectID: project.id, colorHex: "#FF0000")
        }
    }
    edit()
    #expect(notifications == 2) // One area update and one history update, regardless of history size.
    for (index, original) in sessions.enumerated() {
        var expected = original
        if index % 2 == 0 {
            if rename { expected.projectName = "renamed" } else { expected.projectColorHex = "#FF0000" }
        }
        #expect(model.sessions[index] == expected)
    }
    edit()
    #expect(notifications == 2)
    model.flushPendingSaves()
    #expect(try store.load().sessions == model.sessions)
    withExtendedLifetime(subscription) {}
}
