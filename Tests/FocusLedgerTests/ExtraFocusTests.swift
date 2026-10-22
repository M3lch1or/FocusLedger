import FocusLedgerCore
import Foundation
import Testing
@testable import FocusLedger

private struct RunFixture {
    let folder: URL
    let store: JSONAppDataStore
    let run: ActiveRun

    init(phase: TimerPhase, accumulated: TimeInterval, goalCompleted: Bool, expired: Bool = false) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json"))
        let project = FocusProject(name: "项目")
        let area = FocusArea(name: "领域", colorHex: "#0A84FF", projects: [project])
        let now = Date()
        let start = now.addingTimeInterval(-3120)
        let segmentStart = now.addingTimeInterval(-120)
        var segments = [TimedSegment(startedAt: start, endedAt: segmentStart)]
        if phase == .focusPaused, goalCompleted {
            segments.append(TimedSegment(startedAt: segmentStart, endedAt: now))
        }
        run = ActiveRun(
            phase: phase, areaID: area.id, areaName: area.name, areaColorHex: area.colorHex,
            projectID: project.id, projectName: project.name,
            sessionStartedAt: start, segmentStartedAt: segmentStart,
            targetEndAt: now.addingTimeInterval(expired ? -10 : 180),
            accumulatedFocusSeconds: accumulated, pausedRemainingSeconds: phase == .focusPaused ? 180 : 0,
            plannedFocusSeconds: 3000, restSeconds: 600, focusSegments: segments,
            completedFocusGoalSeconds: goalCompleted ? 3000 : nil,
            extensionFocusSeconds: goalCompleted ? 300 : nil
        )
        try store.save(AppData(areas: [area], selectedAreaID: area.id, selectedProjectID: project.id, activeRun: run))
    }

    func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}

@Test @MainActor func extraFocusPresetsCanBeSortedRemovedAndReloaded() throws {
    let fixture = try RunFixture(phase: .awaitingFocusDecision, accumulated: 3000, goalCompleted: false)
    defer { fixture.cleanUp() }
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)
    #expect(model.extraFocusMinutePresets == [5])
    model.addExtraFocusPreset(15)
    model.addExtraFocusPreset(3)
    model.addExtraFocusPreset(15)
    model.addExtraFocusPreset(0)
    #expect(model.extraFocusMinutePresets == [3, 5, 15])
    model.removeExtraFocusPreset(5)
    #expect(model.extraFocusMinutePresets == [3, 15])
    model.extraFocusMinutePresets = []
    model.flushPendingSaves()
    #expect(AppModel(store: fixture.store, systemEffectsEnabled: false).extraFocusMinutePresets.isEmpty)
}

@Test(arguments: [TimerPhase.focusing, .focusPaused]) @MainActor
func endingExtraFocusRetainsCompletedGoalAndActualExtraTime(phase: TimerPhase) throws {
    let fixture = try RunFixture(phase: phase, accumulated: phase == .focusPaused ? 3120 : 3000, goalCompleted: true)
    defer { fixture.cleanUp() }
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)
    #expect(model.isExtraFocus)
    model.interruptCurrentPhase()
    #expect(model.phase == .awaitingFocusDecision)
    #expect(model.sessions.isEmpty)
    #expect(abs(model.currentExtraFocusedSeconds - 120) < 1)
    #expect(model.currentToast?.title == "额外专注已完成")
    model.finishWithoutRest()
    let record = try #require(model.sessions.first)
    #expect(model.sessions.count == 1)
    #expect(record.completed)
    #expect(record.plannedSeconds == 3000)
    #expect(abs(record.focusedSeconds - 3120) < 1)
    #expect(abs((record.extraFocusedSeconds ?? 0) - 120) < 1)
    model.flushPendingSaves()
    let persisted = try fixture.store.load()
    #expect(persisted.sessions.first?.completed == true)
    #expect(persisted.sessions.first?.extraFocusedSeconds == record.extraFocusedSeconds)
}

@Test @MainActor func originalEarlyInterruptionStillRecordsIncompleteFocus() throws {
    let fixture = try RunFixture(phase: .focusPaused, accumulated: 1200, goalCompleted: false)
    defer { fixture.cleanUp() }
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)
    #expect(!model.isExtraFocus)
    model.interruptCurrentPhase()
    #expect(model.phase == .resting)
    let record = try #require(model.sessions.first)
    #expect(!record.completed)
    #expect(record.focusedSeconds == 1200)
    #expect(record.extraFocusedSeconds == nil)
    model.flushPendingSaves()
}

@Test(arguments: [TimerPhase.focusing, .focusPaused], [false, true]) @MainActor
func stoppingFocusWithoutRestRecordsActualTimeAndEndsRun(phase: TimerPhase, goalCompleted: Bool) throws {
    let accumulated: TimeInterval = goalCompleted ? (phase == .focusPaused ? 3120 : 3000) : 1200
    let fixture = try RunFixture(phase: phase, accumulated: accumulated, goalCompleted: goalCompleted)
    defer { fixture.cleanUp() }
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)

    model.stopFocusWithoutRest()

    #expect(model.phase == .idle)
    #expect(model.activeRun == nil)
    let record = try #require(model.sessions.first)
    let expectedSeconds = accumulated + (phase == .focusing ? 120 : 0)
    #expect(abs(record.focusedSeconds - expectedSeconds) < 1)
    #expect(record.completed == goalCompleted)
    #expect(record.restedSeconds == 0)
    let segmentEnd = try #require(record.focusSegments?.last?.endedAt)
    let expectedEnd = phase == .focusPaused
        ? try #require(fixture.run.focusSegments?.last?.endedAt) : record.endedAt
    #expect(abs(segmentEnd.timeIntervalSince(expectedEnd)) < 0.001)
    if goalCompleted {
        #expect(abs((record.extraFocusedSeconds ?? 0) - 120) < 1)
    }
    model.stopFocusWithoutRest()
    #expect(model.sessions.count == 1)
    model.flushPendingSaves()
    let persisted = try fixture.store.load()
    #expect(persisted.activeRun == nil)
    #expect(persisted.sessions.count == 1)
    #expect(persisted.sessions.first?.focusedSeconds == record.focusedSeconds)
}

@Test @MainActor func stoppingCompletedFocusWithoutRestFinishesRun() throws {
    let fixture = try RunFixture(phase: .awaitingFocusDecision, accumulated: 3000, goalCompleted: false)
    defer { fixture.cleanUp() }
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)
    model.stopFocusWithoutRest()
    #expect(model.phase == .idle)
    #expect(model.sessions.count == 1)
    #expect(model.sessions.first?.completed == true)
    #expect(model.sessions.first?.focusedSeconds == 3000)
    #expect(model.sessions.first?.restedSeconds == 0)
    model.flushPendingSaves()
}

@Test @MainActor func extensionUsesSelectedDurationAndKeepsOriginalGoalAcrossReload() throws {
    let fixture = try RunFixture(phase: .awaitingFocusDecision, accumulated: 3300, goalCompleted: true)
    defer { fixture.cleanUp() }
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)
    model.extendFocus(minutes: 10)
    let run = try #require(model.activeRun)
    #expect(run.completedFocusGoalSeconds == 3000)
    #expect(run.plannedFocusSeconds == 3000)
    #expect(run.extensionFocusSeconds == 600)
    #expect(run.targetEndAt.timeIntervalSince(run.segmentStartedAt) == 600)
    #expect(model.timerProgress > 0.99)
    #expect(model.currentExtraFocusedSeconds >= 300)
    model.pause()
    model.flushPendingSaves()
    let reloaded = AppModel(store: fixture.store, systemEffectsEnabled: false)
    #expect(reloaded.isExtraFocus)
    reloaded.interruptCurrentPhase()
    reloaded.beginRest()
    let record = try #require(reloaded.sessions.first)
    #expect(record.completed)
    #expect((record.extraFocusedSeconds ?? 0) >= 300)
    #expect(reloaded.phase == .resting)
    #expect(reloaded.activeRun?.focusSessionID == record.id)
    reloaded.flushPendingSaves()
}

@Test @MainActor func expiredExtraFocusRecoversAsCompletedAfterRelaunch() throws {
    let fixture = try RunFixture(phase: .focusing, accumulated: 3000, goalCompleted: true, expired: true)
    defer { fixture.cleanUp() }
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)
    #expect(model.phase == .awaitingFocusDecision)
    #expect(abs(model.currentExtraFocusedSeconds - 110) < 1)
    model.finishWithoutRest()
    #expect(model.sessions.first?.completed == true)
    #expect(abs((model.sessions.first?.extraFocusedSeconds ?? 0) - 110) < 1)
    model.flushPendingSaves()
}
