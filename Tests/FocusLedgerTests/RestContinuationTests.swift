import FocusLedgerCore
import Foundation
import Testing
@testable import FocusLedger

private struct RestFixture {
    let folder: URL
    let store: JSONAppDataStore
    let session: FocusSession

    init(phase: TimerPhase, legacy: Bool = false, expired: Bool = false) throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json"))
        let now = Date()
        let area = FocusArea(name: "领域", colorHex: "#0A84FF", projects: [FocusProject(name: "项目")])
        let previous = TimedSegment(startedAt: now.addingTimeInterval(-1000), endedAt: now.addingTimeInterval(-400))
        let currentStart = now.addingTimeInterval(expired ? -310 : -120)
        let previousSegments: [TimedSegment]? = legacy ? nil : [previous]
        session = FocusSession(
            areaID: area.id, areaName: area.name, areaColorHex: area.colorHex,
            startedAt: now.addingTimeInterval(-4000), endedAt: now.addingTimeInterval(-1000),
            focusedSeconds: 3000, plannedSeconds: 3000, completed: true,
            restedSeconds: 600, restSegments: previousSegments
        )
        var segments = previousSegments
        if phase == .restPaused {
            segments?.append(TimedSegment(startedAt: currentStart, endedAt: now))
        }
        let awaiting = phase == .awaitingRestDecision
        let run = ActiveRun(
            phase: phase, areaID: area.id, areaName: area.name, areaColorHex: area.colorHex,
            projectID: area.projects[0].id, projectName: area.projects[0].name,
            sessionStartedAt: session.startedAt,
            segmentStartedAt: awaiting ? previous.startedAt : currentStart,
            targetEndAt: awaiting ? previous.endedAt : currentStart.addingTimeInterval(300),
            pausedRemainingSeconds: phase == .restPaused ? 180 : 0,
            plannedFocusSeconds: 3000, restSeconds: awaiting ? 600 : 300,
            focusSessionID: session.id, restSegments: segments,
            accumulatedRestSeconds: legacy ? nil : 600
        )
        try store.save(AppData(areas: [area], sessions: [session], selectedAreaID: area.id,
                               selectedProjectID: area.projects[0].id, activeRun: run))
    }

    func cleanUp() { try? FileManager.default.removeItem(at: folder) }
}

@Test(arguments: [false, true]) @MainActor
func startRestUsesDurationEditedAfterFocusCompletion(useMenuAction: Bool) throws {
    let fixture = try RestFixture(phase: .awaitingRestDecision)
    defer { fixture.cleanUp() }
    var data = try fixture.store.load()
    data.sessions = []
    data.activeRun?.phase = .awaitingFocusDecision
    data.activeRun?.accumulatedFocusSeconds = 3000
    data.activeRun?.focusSessionID = nil
    data.activeRun?.restSeconds = 600
    try fixture.store.save(data)
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)
    model.restMinutes = 3
    if useMenuAction { model.interruptCurrentPhase() } else { model.beginRest() }
    let run = try #require(model.activeRun)
    #expect(run.phase == .resting)
    #expect(run.restSeconds == 180)
    #expect(run.targetEndAt.timeIntervalSince(run.segmentStartedAt) == 180)
    #expect(run.accumulatedRestSeconds == 0)
    #expect(model.sessions.count == 1)
    model.flushPendingSaves()
}

@Test(arguments: [false, true]) @MainActor
func continuingRestKeepsPriorRestAndExcludesDecisionWaiting(legacy: Bool) throws {
    let fixture = try RestFixture(phase: .awaitingRestDecision, legacy: legacy)
    defer { fixture.cleanUp() }
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)
    model.continueRest(minutes: 7)
    let run = try #require(model.activeRun)
    #expect(run.phase == .resting)
    #expect(run.accumulatedRestSeconds == 600)
    #expect(run.restSeconds == 420)
    #expect(run.targetEndAt.timeIntervalSince(run.segmentStartedAt) == 420)
    #expect(run.focusSessionID == fixture.session.id)
    #expect(model.sessions.count == 1)
    #expect(model.recordedRestSeconds == 600)
    model.interruptCurrentPhase()
    #expect(model.phase == .awaitingRestDecision)
    let record = try #require(model.sessions.first)
    #expect((record.restedSeconds ?? 0) >= 600)
    #expect((record.restedSeconds ?? 0) < 601)
    #expect(record.focusedSeconds == 3000)
    #expect(record.completed)
    model.flushPendingSaves()
}

@Test(arguments: [TimerPhase.resting, .restPaused]) @MainActor
func earlyEndOfContinuedRestAddsActualTimeInsteadOfReplacingIt(phase: TimerPhase) throws {
    let fixture = try RestFixture(phase: phase)
    defer { fixture.cleanUp() }
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)
    model.interruptCurrentPhase()
    #expect(model.phase == .awaitingRestDecision)
    let record = try #require(model.sessions.first)
    #expect(record.id == fixture.session.id)
    #expect(abs((record.restedSeconds ?? 0) - 720) < 1)
    let segmentSeconds = record.restSegments?.reduce(0) { $0 + $1.endedAt.timeIntervalSince($1.startedAt) } ?? 0
    #expect(abs(segmentSeconds - 720) < 1)
    model.continueRest(minutes: 5)
    #expect(abs((model.activeRun?.accumulatedRestSeconds ?? 0) - 720) < 1)
    #expect(model.sessions.count == 1)
    model.flushPendingSaves()
}

@Test @MainActor func expiredContinuedRestRecoversTotalAndCanContinueAgain() throws {
    let fixture = try RestFixture(phase: .resting, expired: true)
    defer { fixture.cleanUp() }
    let model = AppModel(store: fixture.store, systemEffectsEnabled: false)
    #expect(model.phase == .awaitingRestDecision)
    #expect(model.recordedRestSeconds == 900)
    #expect(model.activeRun?.accumulatedRestSeconds == 900)
    #expect(model.sessions.first?.restSegments?.count == 2)
    model.continueRest(minutes: 2)
    #expect(model.activeRun?.accumulatedRestSeconds == 900)
    #expect(model.activeRun?.restSeconds == 120)
    model.pause()
    model.flushPendingSaves()
    let reloaded = AppModel(store: fixture.store, systemEffectsEnabled: false)
    #expect(reloaded.phase == .restPaused)
    #expect(reloaded.activeRun?.accumulatedRestSeconds == 900)
    reloaded.resume()
    reloaded.interruptCurrentPhase()
    #expect(abs(reloaded.recordedRestSeconds - 900) < 1)
    #expect(reloaded.sessions.count == 1)
    reloaded.finishRest()
    #expect(reloaded.activeRun == nil)
    reloaded.flushPendingSaves()
    #expect(abs((try fixture.store.load().sessions.first?.restedSeconds ?? 0) - 900) < 1)
}
