import AppKit
import Combine
import FocusLedgerCore
import Foundation
import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    enum Page: Hashable {
        case timer
        case statistics
        case areas
    }

    @Published private(set) var data: AppData
    @Published private(set) var now = Date()
    @Published var selectedPage: Page = .timer
    @Published var statisticsDate = Date()
    @Published var errorMessage: String?

    private let store: any AppDataStoring
    private var ticker: Timer?

    init(store: any AppDataStoring = JSONAppDataStore()) {
        self.store = store
        do {
            data = try store.load()
        } catch {
            data = AppData()
            errorMessage = "无法读取本地数据：\(error.localizedDescription)"
        }

        normalizeSelection()
        recoverExpiredTimerIfNeeded()
        startTicker()
    }

    var areas: [FocusArea] { data.areas }
    var sessions: [FocusSession] { data.sessions }
    var activeRun: ActiveRun? { data.activeRun }
    var phase: TimerPhase { data.activeRun?.phase ?? .idle }

    var selectedAreaID: UUID? {
        get { data.selectedAreaID }
        set {
            data.selectedAreaID = newValue
            persist()
            objectWillChange.send()
        }
    }

    var focusMinutes: Int {
        get { data.focusMinutes }
        set {
            data.focusMinutes = min(240, max(1, newValue))
            persist()
            objectWillChange.send()
        }
    }

    var restMinutes: Int {
        get { data.restMinutes }
        set {
            data.restMinutes = min(120, max(1, newValue))
            persist()
            objectWillChange.send()
        }
    }

    var dayStartHour: Int {
        get { data.dayStartHour }
        set {
            let clamped = DayBoundary.clamp(newValue)
            guard clamped != data.dayStartHour else { return }
            data.dayStartHour = clamped
            persistAndPublish()
        }
    }

    var isRunning: Bool {
        switch phase {
        case .focusing, .focusPaused, .resting, .restPaused: true
        default: false
        }
    }

    var remainingSeconds: TimeInterval {
        guard let run = data.activeRun else { return 0 }
        switch run.phase {
        case .focusing, .resting:
            return max(0, run.targetEndAt.timeIntervalSince(now))
        case .focusPaused, .restPaused:
            return run.pausedRemainingSeconds
        default:
            return 0
        }
    }

    var menuBarText: String {
        switch phase {
        case .focusing:
            return DurationText.timer(remainingSeconds)
        case .focusPaused:
            return DurationText.timer(remainingSeconds)
        case .awaitingFocusDecision:
            return "时间到"
        case .resting:
            return DurationText.timer(remainingSeconds)
        case .restPaused:
            return DurationText.timer(remainingSeconds)
        case .awaitingRestDecision:
            return "时间到"
        case .idle:
            return "专注账本"
        }
    }

    var menuBarSystemImage: String {
        switch phase {
        case .focusing:
            return "timer"
        case .focusPaused, .restPaused:
            return "pause.circle.fill"
        case .awaitingFocusDecision, .awaitingRestDecision:
            return "bell.fill"
        case .resting:
            return "cup.and.saucer.fill"
        case .idle:
            return "timer"
        }
    }

    var currentFocusedSeconds: TimeInterval {
        guard let run = data.activeRun else { return 0 }
        switch run.phase {
        case .focusing:
            return run.accumulatedFocusSeconds
                + max(0, min(now.timeIntervalSince(run.segmentStartedAt), run.targetEndAt.timeIntervalSince(run.segmentStartedAt)))
        case .focusPaused, .awaitingFocusDecision:
            return run.accumulatedFocusSeconds
        default:
            return 0
        }
    }

    func addArea(name: String, colorHex: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        let area = FocusArea(name: cleanName, colorHex: colorHex)
        data.areas.append(area)
        data.selectedAreaID = area.id
        persistAndPublish()
    }

    func updateArea(_ area: FocusArea, name: String, colorHex: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              let index = data.areas.firstIndex(where: { $0.id == area.id }) else { return }
        data.areas[index].name = cleanName
        data.areas[index].colorHex = colorHex
        persistAndPublish()
    }

    func deleteArea(_ area: FocusArea) {
        guard data.activeRun?.areaID != area.id else {
            errorMessage = "当前计时正在使用这个领域，结束计时后才能删除。"
            return
        }
        data.areas.removeAll { $0.id == area.id }
        normalizeSelection()
        persistAndPublish()
    }

    func startFocus() {
        guard data.activeRun == nil,
              let areaID = data.selectedAreaID,
              let area = data.areas.first(where: { $0.id == areaID }) else { return }

        let start = Date()
        let focusSeconds = TimeInterval(data.focusMinutes * 60)
        data.activeRun = ActiveRun(
            phase: .focusing,
            areaID: area.id,
            areaName: area.name,
            areaColorHex: area.colorHex,
            sessionStartedAt: start,
            segmentStartedAt: start,
            targetEndAt: start.addingTimeInterval(focusSeconds),
            plannedFocusSeconds: focusSeconds,
            restSeconds: TimeInterval(data.restMinutes * 60)
        )
        persistAndPublish()
        NotificationService.requestAuthorization()
        scheduleCurrentNotification()
    }

    func pause() {
        guard var run = data.activeRun else { return }
        let moment = Date()
        switch run.phase {
        case .focusing:
            let segmentElapsed = max(0, min(moment.timeIntervalSince(run.segmentStartedAt), run.targetEndAt.timeIntervalSince(run.segmentStartedAt)))
            run.accumulatedFocusSeconds += segmentElapsed
            run.pausedRemainingSeconds = max(0, run.targetEndAt.timeIntervalSince(moment))
            run.phase = .focusPaused
        case .resting:
            run.pausedRemainingSeconds = max(0, run.targetEndAt.timeIntervalSince(moment))
            run.phase = .restPaused
        default:
            return
        }
        data.activeRun = run
        NotificationService.cancelTimerNotification()
        persistAndPublish()
    }

    func resume() {
        guard var run = data.activeRun else { return }
        let moment = Date()
        switch run.phase {
        case .focusPaused:
            run.phase = .focusing
        case .restPaused:
            run.phase = .resting
        default:
            return
        }
        run.segmentStartedAt = moment
        run.targetEndAt = moment.addingTimeInterval(run.pausedRemainingSeconds)
        run.pausedRemainingSeconds = 0
        data.activeRun = run
        persistAndPublish()
        scheduleCurrentNotification()
    }

    func extendFocusByFiveMinutes() {
        guard var run = data.activeRun, run.phase == .awaitingFocusDecision else { return }
        let start = Date()
        run.phase = .focusing
        run.segmentStartedAt = start
        run.targetEndAt = start.addingTimeInterval(5 * 60)
        data.activeRun = run
        persistAndPublish()
        scheduleCurrentNotification()
        WindowCoordinator.hideMainWindow()
    }

    func beginRest() {
        guard var run = data.activeRun, run.phase == .awaitingFocusDecision else { return }
        recordFocusSession(run: run, completed: true, endedAt: Date())
        let start = Date()
        run.phase = .resting
        run.segmentStartedAt = start
        run.targetEndAt = start.addingTimeInterval(run.restSeconds)
        run.accumulatedFocusSeconds = 0
        run.pausedRemainingSeconds = 0
        data.activeRun = run
        persistAndPublish()
        scheduleCurrentNotification()
        WindowCoordinator.hideMainWindow()
    }

    func finishWithoutRest() {
        guard let run = data.activeRun, run.phase == .awaitingFocusDecision else { return }
        recordFocusSession(run: run, completed: true, endedAt: Date())
        data.activeRun = nil
        NotificationService.cancelTimerNotification()
        persistAndPublish()
    }

    func startNextFocus() {
        guard data.activeRun?.phase == .awaitingRestDecision else { return }
        data.activeRun = nil
        persistAndPublish()
        startFocus()
        WindowCoordinator.hideMainWindow()
    }

    func finishRest() {
        guard data.activeRun?.phase == .awaitingRestDecision else { return }
        data.activeRun = nil
        NotificationService.cancelTimerNotification()
        persistAndPublish()
    }

    func interruptCurrentPhase() {
        guard let run = data.activeRun else { return }
        switch run.phase {
        case .focusing:
            var finalRun = run
            let elapsed = max(0, min(Date().timeIntervalSince(run.segmentStartedAt), run.targetEndAt.timeIntervalSince(run.segmentStartedAt)))
            finalRun.accumulatedFocusSeconds += elapsed
            recordFocusSession(run: finalRun, completed: false, endedAt: Date())
        case .focusPaused:
            recordFocusSession(run: run, completed: false, endedAt: Date())
        case .awaitingFocusDecision:
            recordFocusSession(run: run, completed: true, endedAt: Date())
        case .resting, .restPaused, .awaitingRestDecision, .idle:
            break
        }
        data.activeRun = nil
        NotificationService.cancelTimerNotification()
        persistAndPublish()
        WindowCoordinator.showMainWindow()
    }

    func dailySessions(on day: Date) -> [FocusSession] {
        FocusStatistics.sessions(
            on: day,
            from: data.sessions,
            dayStartHour: data.dayStartHour
        )
    }

    func dailySummaries(on day: Date) -> [AreaSummary] {
        FocusStatistics.summaries(
            on: day,
            from: data.sessions,
            dayStartHour: data.dayStartHour
        )
    }

    func dailyTotal(on day: Date) -> TimeInterval {
        FocusStatistics.total(
            on: day,
            from: data.sessions,
            dayStartHour: data.dayStartHour
        )
    }

    /// The absolute time span the given day label covers under the current boundary.
    func ledgerInterval(for day: Date) -> DateInterval {
        FocusStatistics.interval(ofLedgerDay: day, dayStartHour: data.dayStartHour)
    }

    private func startTicker() {
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(ticker!, forMode: .common)
    }

    private func tick() {
        now = Date()
        recoverExpiredTimerIfNeeded()
    }

    private func recoverExpiredTimerIfNeeded() {
        guard var run = data.activeRun, Date() >= run.targetEndAt else { return }
        switch run.phase {
        case .focusing:
            run.accumulatedFocusSeconds += max(0, run.targetEndAt.timeIntervalSince(run.segmentStartedAt))
            run.phase = .awaitingFocusDecision
            data.activeRun = run
            persistAndPublish()
            WindowCoordinator.showMainWindow()
        case .resting:
            run.phase = .awaitingRestDecision
            data.activeRun = run
            persistAndPublish()
            WindowCoordinator.showMainWindow()
        default:
            break
        }
    }

    private func recordFocusSession(run: ActiveRun, completed: Bool, endedAt: Date) {
        guard run.accumulatedFocusSeconds > 0 else { return }
        data.sessions.append(FocusSession(
            areaID: run.areaID,
            areaName: run.areaName,
            areaColorHex: run.areaColorHex,
            startedAt: run.sessionStartedAt,
            endedAt: endedAt,
            focusedSeconds: run.accumulatedFocusSeconds,
            plannedSeconds: run.plannedFocusSeconds,
            completed: completed
        ))
    }

    private func normalizeSelection() {
        if let selected = data.selectedAreaID,
           data.areas.contains(where: { $0.id == selected }) {
            return
        }
        data.selectedAreaID = data.areas.first?.id
    }

    private func scheduleCurrentNotification() {
        guard let run = data.activeRun else { return }
        switch run.phase {
        case .focusing:
            NotificationService.schedule(
                at: run.targetEndAt,
                title: "专注时间已到",
                body: "\(run.areaName)的本轮专注已完成。"
            )
        case .resting:
            NotificationService.schedule(
                at: run.targetEndAt,
                title: "休息时间已到",
                body: "准备好开始下一轮专注了吗？"
            )
        default:
            break
        }
    }

    private func persistAndPublish() {
        persist()
        objectWillChange.send()
    }

    private func persist() {
        do {
            try store.save(data)
        } catch {
            errorMessage = "无法保存本地数据：\(error.localizedDescription)"
        }
    }
}
