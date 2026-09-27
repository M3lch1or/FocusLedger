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
    @Published var selectedPage: Page = .timer
    @Published var statisticsDate = Date()
    @Published var errorMessage: String?

    private static let themeStorageKey = "focusledger.appearance.theme"
    @Published var theme: AppTheme {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: Self.themeStorageKey)
            applyTheme()
        }
    }

    /// Owns the per-second countdown time; only countdown displays observe it.
    let clock = Clock()

    private let store: any AppDataStoring
    private let saveQueue = DispatchQueue(label: "focus-ledger.save", qos: .utility)

    init(store: any AppDataStoring = JSONAppDataStore()) {
        self.store = store
        let savedThemeRaw = UserDefaults.standard.string(forKey: Self.themeStorageKey)
        self.theme = savedThemeRaw.flatMap(AppTheme.init(rawValue:)) ?? .system

        do {
            data = try store.load()
        } catch {
            data = AppData()
            errorMessage = "无法读取本地数据：\(error.localizedDescription)"
        }

        statisticsDate = FocusStatistics.ledgerDay(of: Date(), dayStartHour: data.dayStartHour)
        normalizeSelection()
        recoverExpiredTimerIfNeeded()
        clock.isLive = { [weak self] in
            guard let phase = self?.phase else { return false }
            switch phase {
            case .focusing, .resting: return true
            default: return false
            }
        }
        clock.onTick = { [weak self] in self?.recoverExpiredTimerIfNeeded() }
        clock.start()
        applyTheme()
    }

    func applyTheme() {
        NSApp?.appearance = theme.nsAppearance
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
            return max(0, run.targetEndAt.timeIntervalSince(clock.now))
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
            return run.accumulatedFocusSeconds + elapsedFocusSeconds(of: run, at: clock.now)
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
        clock.refreshNow()
        data.activeRun = ActiveRun(
            phase: .focusing,
            areaID: area.id,
            areaName: area.name,
            areaColorHex: area.colorHex,
            sessionStartedAt: start,
            segmentStartedAt: start,
            targetEndAt: start.addingTimeInterval(focusSeconds),
            plannedFocusSeconds: focusSeconds,
            restSeconds: TimeInterval(data.restMinutes * 60),
            focusSegments: []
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
            appendSegment(&run.focusSegments, from: run.segmentStartedAt, until: moment, deadline: run.targetEndAt)
            run.pausedRemainingSeconds = max(0, run.targetEndAt.timeIntervalSince(moment))
            run.phase = .focusPaused
        case .resting:
            appendSegment(&run.restSegments, from: run.segmentStartedAt, until: moment, deadline: run.targetEndAt)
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
        clock.refreshNow()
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
        clock.refreshNow()
        run.phase = .focusing
        run.segmentStartedAt = start
        run.targetEndAt = start.addingTimeInterval(5 * 60)
        data.activeRun = run
        persist()
        scheduleCurrentNotification()
        WindowCoordinator.hideMainWindow()
    }

    func beginRest() {
        guard let run = data.activeRun, run.phase == .awaitingFocusDecision else { return }
        let sessionID = recordFocusSession(run: run, completed: true, endedAt: Date(), includeZero: true)
        enterRest(closing: run, focusSessionID: sessionID)
    }

    func finishWithoutRest() {
        guard let run = data.activeRun, run.phase == .awaitingFocusDecision else { return }
        _ = recordFocusSession(run: run, completed: true, endedAt: Date())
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
        case .focusing, .focusPaused:
            var finalRun = run
            if run.phase == .focusing {
                let moment = Date()
                finalRun.accumulatedFocusSeconds += elapsedFocusSeconds(of: run, at: moment)
                appendSegment(&finalRun.focusSegments, from: run.segmentStartedAt, until: moment, deadline: run.targetEndAt)
            }
            let sessionID = recordFocusSession(run: finalRun, completed: false, endedAt: Date(), includeZero: true)
            // Interrupting focus still leads into the rest that follows it.
            enterRest(closing: finalRun, focusSessionID: sessionID)
            return
        case .awaitingFocusDecision:
            let sessionID = recordFocusSession(run: run, completed: true, endedAt: Date(), includeZero: true)
            enterRest(closing: run, focusSessionID: sessionID)
            return
        case .resting, .restPaused:
            recordRest(run: run, endedAt: Date())
        case .awaitingRestDecision, .idle:
            break
        }
        data.activeRun = nil
        NotificationService.cancelTimerNotification()
        persist()
        showTimerPage()
    }

    /// Restarts the run's rest countdown from now. The focus time must already
    /// be banked in `run.accumulatedFocusSeconds` and recorded by the caller.
    private func enterRest(closing run: ActiveRun, focusSessionID: UUID?) {
        let start = Date()
        clock.refreshNow()
        var next = run
        next.phase = .resting
        next.segmentStartedAt = start
        next.targetEndAt = start.addingTimeInterval(run.restSeconds)
        next.accumulatedFocusSeconds = 0
        next.pausedRemainingSeconds = 0
        next.focusSessionID = focusSessionID
        next.restSegments = []
        data.activeRun = next
        persist()
        scheduleCurrentNotification()
        WindowCoordinator.hideMainWindow()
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

    /// The absolute time span the given day label covers under the current boundary.
    func ledgerInterval(for day: Date) -> DateInterval {
        FocusStatistics.interval(ofLedgerDay: day, dayStartHour: data.dayStartHour)
    }

    private func recoverExpiredTimerIfNeeded() {
        guard var run = data.activeRun, Date() >= run.targetEndAt else { return }
        switch run.phase {
        case .focusing:
            run.accumulatedFocusSeconds += max(0, run.targetEndAt.timeIntervalSince(run.segmentStartedAt))
            appendSegment(&run.focusSegments, from: run.segmentStartedAt, until: run.targetEndAt, deadline: run.targetEndAt)
            run.phase = .awaitingFocusDecision
            data.activeRun = run
            persist()
            showTimerPage()
        case .resting:
            recordRest(run: run, endedAt: run.targetEndAt)
            run.phase = .awaitingRestDecision
            data.activeRun = run
            persist()
            showTimerPage()
        default:
            break
        }
    }

    private func showTimerPage() {
        selectedPage = .timer
        WindowCoordinator.showMainWindow()
    }

    private func elapsedFocusSeconds(of run: ActiveRun, at moment: Date) -> TimeInterval {
        max(0, min(
            moment.timeIntervalSince(run.segmentStartedAt),
            run.targetEndAt.timeIntervalSince(run.segmentStartedAt)
        ))
    }

    private func appendSegment(
        _ segments: inout [TimedSegment]?,
        from start: Date,
        until end: Date,
        deadline: Date
    ) {
        guard segments != nil else { return }
        let stop = min(end, deadline)
        if stop > start {
            segments?.append(TimedSegment(startedAt: start, endedAt: stop))
        }
    }

    @discardableResult
    private func recordFocusSession(
        run: ActiveRun,
        completed: Bool,
        endedAt: Date,
        includeZero: Bool = false
    ) -> UUID? {
        guard includeZero || run.accumulatedFocusSeconds > 0 else { return nil }
        let session = FocusSession(
            areaID: run.areaID,
            areaName: run.areaName,
            areaColorHex: run.areaColorHex,
            startedAt: run.sessionStartedAt,
            endedAt: endedAt,
            focusedSeconds: run.accumulatedFocusSeconds,
            plannedSeconds: run.plannedFocusSeconds,
            completed: completed,
            restedSeconds: 0,
            focusSegments: run.focusSegments
        )
        data.sessions.append(session)
        return session.id
    }

    private func recordRest(run: ActiveRun, endedAt: Date) {
        guard let sessionID = run.focusSessionID,
              let index = data.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        let remaining = run.phase == .restPaused
            ? run.pausedRemainingSeconds
            : max(0, run.targetEndAt.timeIntervalSince(endedAt))
        data.sessions[index].restedSeconds = min(run.restSeconds, max(0, run.restSeconds - remaining))
        var segments = run.restSegments
        if run.phase == .resting {
            appendSegment(&segments, from: run.segmentStartedAt, until: endedAt, deadline: run.targetEndAt)
        }
        data.sessions[index].restSegments = segments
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
        // Encoding and writing the whole history happens off the main thread;
        // the serial queue keeps write order identical to call order.
        let snapshot = data
        let store = self.store
        saveQueue.async { [weak self] in
            do {
                try store.save(snapshot)
            } catch {
                Task { @MainActor [weak self] in
                    self?.errorMessage = "无法保存本地数据：\(error.localizedDescription)"
                }
            }
        }
    }
}
