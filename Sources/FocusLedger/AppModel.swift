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
        }
    }

    var focusMinutes: Int {
        get { data.focusMinutes }
        set {
            data.focusMinutes = min(240, max(1, newValue))
            persist()
        }
    }

    var restMinutes: Int {
        get { data.restMinutes }
        set {
            data.restMinutes = min(120, max(1, newValue))
            persist()
        }
    }

    var dayStartHour: Int {
        get { data.dayStartHour }
        set {
            data.dayStartHour = newValue
            persist()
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

    /// Fraction of the current timer still left, for the progress ring.
    var timerProgress: Double {
        guard let run = data.activeRun else { return 0 }
        let total: TimeInterval
        switch run.phase {
        case .focusing, .focusPaused, .awaitingFocusDecision:
            total = run.plannedFocusSeconds
        case .resting, .restPaused, .awaitingRestDecision:
            total = run.restSeconds
        case .idle:
            return 0
        }
        guard total > 0 else { return 0 }
        return min(1, max(0, remainingSeconds / total))
    }

    var menuBarText: String {
        switch phase {
        case .awaitingFocusDecision, .awaitingRestDecision: "时间到"
        case .idle: "专注账本"
        default: DurationText.timer(remainingSeconds)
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
            return run.accumulatedFocusSeconds + elapsedFocusSeconds(of: run, at: now)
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
        persist()
    }

    func updateArea(_ area: FocusArea, name: String, colorHex: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              let index = data.areas.firstIndex(where: { $0.id == area.id }) else { return }
        data.areas[index].name = cleanName
        data.areas[index].colorHex = colorHex
        persist()
    }

    func deleteArea(_ area: FocusArea) {
        guard data.activeRun?.areaID != area.id else {
            errorMessage = "当前计时正在使用这个领域，结束计时后才能删除。"
            return
        }
        data.areas.removeAll { $0.id == area.id }
        normalizeSelection()
        persist()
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
        persist()
        NotificationService.requestAuthorization()
        scheduleCurrentNotification()
    }

    func pause() {
        guard var run = data.activeRun else { return }
        let moment = Date()
        switch run.phase {
        case .focusing:
            run.accumulatedFocusSeconds += elapsedFocusSeconds(of: run, at: moment)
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
        persist()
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
        persist()
        scheduleCurrentNotification()
    }

    func extendFocusByFiveMinutes() {
        guard var run = data.activeRun, run.phase == .awaitingFocusDecision else { return }
        let start = Date()
        run.phase = .focusing
        run.segmentStartedAt = start
        run.targetEndAt = start.addingTimeInterval(5 * 60)
        data.activeRun = run
        persist()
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
        persist()
        scheduleCurrentNotification()
        WindowCoordinator.hideMainWindow()
    }

    func finishWithoutRest() {
        guard let run = data.activeRun, run.phase == .awaitingFocusDecision else { return }
        recordFocusSession(run: run, completed: true, endedAt: Date())
        data.activeRun = nil
        NotificationService.cancelTimerNotification()
        persist()
    }

    func startNextFocus() {
        guard data.activeRun?.phase == .awaitingRestDecision else { return }
        data.activeRun = nil
        startFocus()
        WindowCoordinator.hideMainWindow()
    }

    func finishRest() {
        guard data.activeRun?.phase == .awaitingRestDecision else { return }
        data.activeRun = nil
        NotificationService.cancelTimerNotification()
        persist()
    }

    func interruptCurrentPhase() {
        guard let run = data.activeRun else { return }
        switch run.phase {
        case .focusing:
            var finalRun = run
            finalRun.accumulatedFocusSeconds += elapsedFocusSeconds(of: run, at: Date())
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
        persist()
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

    func hourlyTotals(on day: Date) -> [HourBucket] {
        FocusStatistics.hourlyTotals(
            on: day,
            from: data.sessions,
            dayStartHour: data.dayStartHour
        )
    }

    /// Ledger-day totals across the whole history, keyed by the day label.
    func dailyTotals() -> [Date: TimeInterval] {
        FocusStatistics.dailyTotals(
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
            persist()
            WindowCoordinator.showMainWindow()
        case .resting:
            run.phase = .awaitingRestDecision
            data.activeRun = run
            persist()
            WindowCoordinator.showMainWindow()
        default:
            break
        }
    }

    private func elapsedFocusSeconds(of run: ActiveRun, at moment: Date) -> TimeInterval {
        max(0, min(
            moment.timeIntervalSince(run.segmentStartedAt),
            run.targetEndAt.timeIntervalSince(run.segmentStartedAt)
        ))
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

    private func persist() {
        do {
            try store.save(data)
        } catch {
            errorMessage = "无法保存本地数据：\(error.localizedDescription)"
        }
    }
}
