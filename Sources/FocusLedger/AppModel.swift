import AppKit
import Combine
import FocusLedgerCore
import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    enum Page: Hashable {
        case timer
        case statistics
        case areas
        case settings

        var title: String {
            switch self {
            case .timer: return "计时"
            case .statistics: return "统计"
            case .areas: return "领域"
            case .settings: return "设置"
            }
        }
    }

    @Published private(set) var data: AppData
    /// Navigation changes must not invalidate every observer of the ledger.
    let navigation = PageNavigation()
    var selectedPage: Page {
        get { navigation.selectedPage }
        set { navigation.selectedPage = newValue }
    }
    @Published var statisticsDate = Date()
    @Published var errorMessage: String?
    @Published var isShowingManualEntry = false

    // MARK: - Micro-Interactions & Delights
    @Published var confettiTrigger: Int = 0
    @Published var currentToast: ToastMessage? = nil

    private let settingsStore: any AppSettingsStoring
    @Published var theme: AppTheme {
        didSet {
            settingsStore.saveThemeRawValue(theme.rawValue)
            applyTheme()
            if !isApplyingRemoteSync {
                webDAVSync.notifyLocalDataDidChange()
            }
        }
    }

    /// Owns the per-second countdown time; only countdown displays observe it.
    let clock = Clock()
    let webDAVSync: WebDAVSyncService

    private let store: any AppDataStoring
    private let systemEffectsEnabled: Bool
    private var loadFailureMessage: String?
    private var isApplyingRemoteSync = false
    nonisolated(unsafe) private var foregroundObserver: (any NSObjectProtocol)?
    private var statisticsCache: [AnyHashable: Any] = [:]
    private lazy var dataWriter = CoalescingAppDataWriter(store: store) { [weak self] error in
        Task { @MainActor [weak self] in
            self?.errorMessage = "无法保存本地数据：\(error.localizedDescription)"
        }
    }

    /// Keys include the requested range and calendar. History, area and boundary
    /// edits invalidate derived values; navigation and timer configuration reuse them.
    func cachedStatistics<Key: Hashable, Value>(for key: Key, compute: () -> Value) -> Value {
        if let cached = statisticsCache[AnyHashable(key)] as? Value { return cached }
        let value = compute()
        if statisticsCache.count >= 64 { statisticsCache.removeAll(keepingCapacity: true) }
        statisticsCache[AnyHashable(key)] = value
        return value
    }

    @discardableResult
    func flushPendingSaves() -> Bool {
        let saved = dataWriter.flush()
        if !saved { errorMessage = "无法保存本地数据，修改仍保留在内存中。请检查磁盘空间与权限后重试退出。" }
        return saved
    }

    init(
        store: any AppDataStoring = JSONAppDataStore(),
        systemEffectsEnabled: Bool = true,
        webDAVConfigStore: (any WebDAVConfigStoring)? = nil,
        syncStateStore: (any SyncStateStoring)? = nil,
        webDAVClient: WebDAVClient = WebDAVClient(),
        settingsStore: (any AppSettingsStoring)? = nil,
        autoSyncDebounceNanoseconds: UInt64 = 2_000_000_000
    ) {
        self.store = store
        self.systemEffectsEnabled = systemEffectsEnabled

        let resolvedConfigStore: any WebDAVConfigStoring
        let resolvedSyncStateStore: any SyncStateStoring
        let resolvedSettingsStore: any AppSettingsStoring

        if let jsonStore = store as? JSONAppDataStore {
            if jsonStore.fileURL == JSONAppDataStore().fileURL {
                resolvedConfigStore = webDAVConfigStore ?? JSONWebDAVConfigStore()
                resolvedSyncStateStore = syncStateStore ?? JSONSyncStateStore()
                resolvedSettingsStore = settingsStore ?? UserDefaultsAppSettingsStore()
            } else {
                let folder = jsonStore.fileURL.deletingLastPathComponent()
                resolvedConfigStore = webDAVConfigStore
                    ?? JSONWebDAVConfigStore(fileURL: folder.appendingPathComponent("webdav-config.json"))
                resolvedSyncStateStore = syncStateStore
                    ?? JSONSyncStateStore(fileURL: folder.appendingPathComponent("webdav-sync-state.json"))
                resolvedSettingsStore = settingsStore ?? InMemoryAppSettingsStore()
            }
        } else {
            resolvedConfigStore = webDAVConfigStore ?? InMemoryWebDAVConfigStore()
            resolvedSyncStateStore = syncStateStore ?? InMemorySyncStateStore()
            resolvedSettingsStore = settingsStore ?? InMemoryAppSettingsStore()
        }

        self.settingsStore = resolvedSettingsStore
        self.webDAVSync = WebDAVSyncService(
            configStore: resolvedConfigStore,
            stateStore: resolvedSyncStateStore,
            client: webDAVClient,
            autoSyncDebounceNanoseconds: autoSyncDebounceNanoseconds
        )
        let savedThemeRaw = resolvedSettingsStore.loadThemeRawValue()
        self.theme = AppTheme(rawValue: savedThemeRaw) ?? .system

        do {
            data = try store.load()
        } catch {
            data = AppData()
            loadFailureMessage = "无法读取本地数据：\(error.localizedDescription)。已暂停保存以保护原文件，请修复数据文件后重新打开应用。"
            errorMessage = loadFailureMessage
        }

        statisticsDate = FocusStatistics.ledgerDay(of: Date(), dayStartHour: data.dayStartHour)
        normalizeSelection()
        if synchronizeAreaColors() { persist() }
        recoverExpiredTimerIfNeeded()
        clock.onTick = { [weak self] in self?.recoverExpiredTimerIfNeeded() }
        synchronizeClock()
        applyTheme()

        webDAVSync.bind(
            snapshotProvider: { [weak self] in
                self?.currentSyncContext() ?? SyncSnapshotContext(
                    appData: AppData(),
                    uiSettings: SyncUISettings(),
                    canSync: false
                )
            },
            applyMergedPayload: { [weak self] payload in
                self?.applySyncedPayload(payload)
            }
        )

        if systemEffectsEnabled {
            webDAVSync.syncIfNeededOnForeground()
            foregroundObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.webDAVSync.syncIfNeededOnForeground()
                }
            }
        }
    }

    deinit {
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
    }

    func applyTheme() {
        NSApp?.appearance = theme.nsAppearance
    }

    var areas: [FocusArea] { data.areas }
    var sessions: [FocusSession] { data.sessions }
    var colorGroups: [ColorGroupCard] { data.colorGroups }

    func saveColorGroup(_ group: ColorGroupCard) {
        guard let clean = group.normalized else { return }
        if let index = data.colorGroups.firstIndex(where: { $0.id == clean.id }) {
            guard data.colorGroups[index] != clean else { return }
            data.colorGroups[index] = clean
        } else {
            data.colorGroups.append(clean)
        }
        persist(invalidatingStatistics: false)
    }

    func deleteColorGroup(_ group: ColorGroupCard) {
        data.colorGroups.removeAll { $0.id == group.id }
        persist(invalidatingStatistics: false)
    }

    func suggestedProjectColor(areaColorHex: String, existingColors: [String]) -> String {
        if let group = colorGroups.first(where: { $0.primaryHex.caseInsensitiveCompare(areaColorHex) == .orderedSame }),
           !group.supportingHexes.isEmpty {
            let used = Set(existingColors.map { $0.uppercased() })
            return group.supportingHexes.first { !used.contains($0.uppercased()) }
                ?? group.supportingHexes[existingColors.count % group.supportingHexes.count]
        }
        return AreaPalette.defaultProjectColor(index: existingColors.count, areaColorHex: areaColorHex)
    }
    var activeRun: ActiveRun? { data.activeRun }
    var phase: TimerPhase { data.activeRun?.phase ?? .idle }

    var selectedAreaID: UUID? {
        get { data.selectedAreaID }
        set {
            guard newValue != data.selectedAreaID else { return }
            data.selectedAreaID = newValue
            normalizeSelection()
            persist(invalidatingStatistics: false)
        }
    }

    var selectedProjectID: UUID? {
        get { data.selectedProjectID }
        set {
            guard newValue != data.selectedProjectID else { return }
            data.selectedProjectID = newValue
            persist(invalidatingStatistics: false)
        }
    }

    var focusMinutes: Int {
        get { data.focusMinutes }
        set {
            let minutes = min(240, max(1, newValue))
            guard minutes != data.focusMinutes else { return }
            data.focusMinutes = minutes
            persist(invalidatingStatistics: false)
        }
    }

    var restMinutes: Int {
        get { data.restMinutes }
        set {
            let minutes = min(120, max(1, newValue))
            guard minutes != data.restMinutes else { return }
            data.restMinutes = minutes
            persist(invalidatingStatistics: false)
        }
    }

    var focusMinutePresets: [Int] {
        get { data.focusMinutePresets.sorted() }
        set {
            let sanitized = Array(Set(newValue.filter { $0 >= 1 && $0 <= 240 })).sorted()
            data.focusMinutePresets = sanitized.isEmpty ? [25, 45, 50, 60, 90] : sanitized
            persist(invalidatingStatistics: false)
        }
    }

    var restMinutePresets: [Int] {
        get { data.restMinutePresets }
        set {
            let sanitized = Array(Set(newValue.filter { $0 >= 1 && $0 <= 120 })).sorted()
            data.restMinutePresets = sanitized.isEmpty ? [5, 10, 15, 20] : sanitized
            persist(invalidatingStatistics: false)
        }
    }

    var extraFocusMinutePresets: [Int] {
        get { data.extraFocusMinutePresets.sorted() }
        set {
            data.extraFocusMinutePresets = Array(Set(newValue.filter { (1...240).contains($0) })).sorted()
            persist(invalidatingStatistics: false)
        }
    }

    func addExtraFocusPreset(_ minutes: Int) {
        guard (1...240).contains(minutes) else { return }
        extraFocusMinutePresets = extraFocusMinutePresets + [minutes]
    }

    func removeExtraFocusPreset(_ minutes: Int) {
        extraFocusMinutePresets = extraFocusMinutePresets.filter { $0 != minutes }
    }

    func addFocusPreset(_ minutes: Int) {
        var current = focusMinutePresets
        if !current.contains(minutes) && minutes >= 1 && minutes <= 240 {
            current.append(minutes)
            focusMinutePresets = current
        }
    }

    func removeFocusPreset(_ minutes: Int) {
        var current = focusMinutePresets
        current.removeAll { $0 == minutes }
        focusMinutePresets = current
    }

    func resetFocusPresets() {
        focusMinutePresets = [25, 45, 50, 60, 90]
    }

    func addRestPreset(_ minutes: Int) {
        var current = restMinutePresets
        if !current.contains(minutes) && minutes >= 1 && minutes <= 120 {
            current.append(minutes)
            restMinutePresets = current
        }
    }

    func removeRestPreset(_ minutes: Int) {
        var current = restMinutePresets
        current.removeAll { $0 == minutes }
        restMinutePresets = current
    }

    func resetRestPresets() {
        restMinutePresets = [5, 10, 15, 20]
    }

    var dayStartHour: Int {
        get { data.dayStartHour }
        set {
            let hour = DayBoundary.clamp(newValue)
            guard hour != data.dayStartHour else { return }
            let now = Date()
            let wasShowingToday = Calendar.current.isDate(
                statisticsDate,
                inSameDayAs: FocusStatistics.ledgerDay(of: now, dayStartHour: data.dayStartHour)
            )
            data.dayStartHour = hour
            if wasShowingToday {
                statisticsDate = FocusStatistics.ledgerDay(of: now, dayStartHour: hour)
            }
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
            total = run.extensionFocusSeconds ?? run.plannedFocusSeconds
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

    var isExtraFocus: Bool {
        guard let run = data.activeRun, [.focusing, .focusPaused, .awaitingFocusDecision].contains(run.phase) else { return false }
        return run.completedFocusGoalSeconds != nil || run.hasCompletedFocusGoal
    }

    var currentExtraFocusedSeconds: TimeInterval {
        guard let run = data.activeRun, isExtraFocus else { return 0 }
        return max(0, currentFocusedSeconds - (run.completedFocusGoalSeconds ?? run.plannedFocusSeconds))
    }

    func addArea(name: String, colorHex: String, initialProjects: [String] = []) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        var projects: [FocusProject] = []
        let projectNames = initialProjects
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for title in projectNames {
            projects.append(FocusProject(name: title, colorHex: suggestedProjectColor(
                areaColorHex: colorHex, existingColors: projects.map(\.colorHex)
            )))
        }
        let area = FocusArea(name: cleanName, colorHex: colorHex, projects: projects)
        data.areas.append(area)
        data.selectedAreaID = area.id
        data.selectedProjectID = area.projects.first?.id
        persist()
    }

    func updateArea(_ area: FocusArea, name: String, colorHex: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              let index = data.areas.firstIndex(where: { $0.id == area.id }),
              data.areas[index].name != cleanName || data.areas[index].colorHex != colorHex else { return }
        let colorChanged = data.areas[index].colorHex != colorHex
        data.areas[index].name = cleanName
        data.areas[index].colorHex = colorHex
        if colorChanged { _ = synchronizeAreaColors() }
        persist(coalescing: true)
    }

    /// Area colors are editable presentation settings, like project colors.
    /// Keep snapshots consistent, including records written before this fix.
    /// Publish the history once instead of once per matching session.
    @discardableResult
    private func synchronizeAreaColors() -> Bool {
        let colors = Dictionary(uniqueKeysWithValues: data.areas.map { ($0.id, $0.colorHex) })
        var sessions = data.sessions
        var historyChanged = false
        for index in sessions.indices {
            if let color = colors[sessions[index].areaID], sessions[index].areaColorHex != color {
                sessions[index].areaColorHex = color
                historyChanged = true
            }
        }
        if historyChanged { data.sessions = sessions }

        var runChanged = false
        if var run = data.activeRun, let color = colors[run.areaID], run.areaColorHex != color {
            run.areaColorHex = color
            data.activeRun = run
            runChanged = true
        }
        return historyChanged || runChanged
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

    @discardableResult
    func addProject(toAreaID areaID: UUID, name: String, colorHex: String? = nil) -> FocusProject? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              let index = data.areas.firstIndex(where: { $0.id == areaID }) else { return nil }
        let chosenColor = colorHex ?? suggestedProjectColor(
            areaColorHex: data.areas[index].colorHex,
            existingColors: data.areas[index].projects.map(\.colorHex)
        )
        let project = FocusProject(name: cleanName, colorHex: chosenColor)
        data.areas[index].projects.append(project)
        if data.selectedAreaID == areaID {
            data.selectedProjectID = project.id
        }
        persist()
        return project
    }

    func updateProjectColor(inAreaID areaID: UUID, projectID: UUID, colorHex: String) {
        guard let areaIndex = data.areas.firstIndex(where: { $0.id == areaID }),
              let projIndex = data.areas[areaIndex].projects.firstIndex(where: { $0.id == projectID }),
              data.areas[areaIndex].projects[projIndex].colorHex != colorHex else { return }
        data.areas[areaIndex].projects[projIndex].colorHex = colorHex
        if data.activeRun?.projectID == projectID {
            data.activeRun?.projectColorHex = colorHex
        }
        var sessions = data.sessions
        for index in sessions.indices where sessions[index].projectID == projectID {
            sessions[index].projectColorHex = colorHex
        }
        data.sessions = sessions
        persist()
    }

    func renameProject(inAreaID areaID: UUID, projectID: UUID, newName: String) {
        let cleanName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              let areaIndex = data.areas.firstIndex(where: { $0.id == areaID }),
              let projIndex = data.areas[areaIndex].projects.firstIndex(where: { $0.id == projectID }),
              data.areas[areaIndex].projects[projIndex].name != cleanName else { return }
        data.areas[areaIndex].projects[projIndex].name = cleanName
        var sessions = data.sessions
        for index in sessions.indices where sessions[index].projectID == projectID {
            sessions[index].projectName = cleanName
        }
        data.sessions = sessions
        if data.activeRun?.projectID == projectID {
            data.activeRun?.projectName = cleanName
        }
        persist()
    }

    func toggleProjectArchive(inAreaID areaID: UUID, projectID: UUID) {
        guard let areaIndex = data.areas.firstIndex(where: { $0.id == areaID }),
              let projIndex = data.areas[areaIndex].projects.firstIndex(where: { $0.id == projectID }) else { return }
        let newState = !data.areas[areaIndex].projects[projIndex].isArchived
        data.areas[areaIndex].projects[projIndex].isArchived = newState
        if newState && data.selectedProjectID == projectID {
            normalizeSelection()
        }
        persist()
    }

    func deleteProject(inAreaID areaID: UUID, projectID: UUID) {
        guard let areaIndex = data.areas.firstIndex(where: { $0.id == areaID }) else { return }
        data.areas[areaIndex].projects.removeAll { $0.id == projectID }
        if data.selectedProjectID == projectID {
            normalizeSelection()
        }
        persist()
    }

    /// Updates the focus area of an existing historical session.
    func updateSessionArea(sessionID: UUID, to newArea: FocusArea, project: FocusProject? = nil) {
        guard let index = data.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        data.sessions[index].areaID = newArea.id
        data.sessions[index].areaName = newArea.name
        data.sessions[index].areaColorHex = newArea.colorHex
        data.sessions[index].projectID = project?.id
        data.sessions[index].projectName = project?.name
        data.sessions[index].projectColorHex = project?.colorHex
        persist()
    }

    /// Deletes a historical focus session.
    func deleteSession(id: UUID) {
        data.sessions.removeAll { $0.id == id }
        persist()
        showToast(icon: "trash.fill", title: "专注记录已删除", tint: .red)
    }

    /// Adds a manually backfilled focus session.
    @discardableResult
    func addManualSession(
        area: FocusArea,
        project: FocusProject? = nil,
        startedAt: Date,
        endedAt: Date
    ) -> FocusSession? {
        guard endedAt > startedAt else { return nil }
        let focusedSeconds = endedAt.timeIntervalSince(startedAt)
        let session = FocusSession(
            id: UUID(),
            areaID: area.id,
            areaName: area.name,
            areaColorHex: area.colorHex,
            projectID: project?.id,
            projectName: project?.name,
            projectColorHex: project?.colorHex,
            startedAt: startedAt,
            endedAt: endedAt,
            focusedSeconds: focusedSeconds,
            plannedSeconds: focusedSeconds,
            completed: true,
            restedSeconds: 0,
            focusSegments: [TimedSegment(startedAt: startedAt, endedAt: endedAt)],
            restSegments: []
        )
        data.sessions.append(session)
        statisticsDate = FocusStatistics.ledgerDay(of: startedAt, dayStartHour: data.dayStartHour)
        persist()
        triggerCelebration()
        let projectSuffix = (project?.name.isEmpty == false) ? " · \(project!.name)" : ""
        showToast(
            icon: "checkmark.circle.fill",
            title: "已成功补录专注记录",
            subtitle: "\(area.name)\(projectSuffix) · \(DurationText.readable(focusedSeconds))",
            tint: Color(hex: area.colorHex)
        )
        return session
    }

    /// Updates the focus area and project for the currently running focus or rest session.
    func updateActiveRun(area: FocusArea, project: FocusProject) {
        guard var run = data.activeRun else { return }
        run.areaID = area.id
        run.areaName = area.name
        run.areaColorHex = area.colorHex
        run.projectID = project.id
        run.projectName = project.name
        run.projectColorHex = project.colorHex
        data.activeRun = run

        // If the focus phase has already concluded and recorded a session (e.g. resting), update that session too.
        if let sessionID = run.focusSessionID,
           let index = data.sessions.firstIndex(where: { $0.id == sessionID }) {
            data.sessions[index].areaID = area.id
            data.sessions[index].areaName = area.name
            data.sessions[index].areaColorHex = area.colorHex
            data.sessions[index].projectID = project.id
            data.sessions[index].projectName = project.name
            data.sessions[index].projectColorHex = project.colorHex
        }

        persist()
        scheduleCurrentNotification()
    }

    func startFocus() {
        guard data.activeRun == nil,
              let areaID = data.selectedAreaID,
              let area = data.areas.first(where: { $0.id == areaID }),
              let projectID = data.selectedProjectID,
              let project = area.projects.first(where: { $0.id == projectID && !$0.isArchived }) else { return }

        let start = Date()
        let focusSeconds = TimeInterval(data.focusMinutes * 60)
        clock.refreshNow()
        data.activeRun = ActiveRun(
            phase: .focusing,
            areaID: area.id,
            areaName: area.name,
            areaColorHex: area.colorHex,
            projectID: project.id,
            projectName: project.name,
            projectColorHex: project.colorHex,
            sessionStartedAt: start,
            segmentStartedAt: start,
            targetEndAt: start.addingTimeInterval(focusSeconds),
            plannedFocusSeconds: focusSeconds,
            restSeconds: TimeInterval(data.restMinutes * 60),
            focusSegments: []
        )
        persist(invalidatingStatistics: false)
        if systemEffectsEnabled { NotificationService.requestAuthorization() }
        scheduleCurrentNotification()
        showToast(
            icon: "brain.head.profile",
            title: "进入心流专注",
            subtitle: "\(area.name) · \(project.name) (\(data.focusMinutes) 分钟)",
            tint: Color(hex: area.colorHex)
        )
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
        cancelTimerNotification()
        persist(invalidatingStatistics: false)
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
        persist(invalidatingStatistics: false)
        scheduleCurrentNotification()
    }

    func extendFocus(minutes: Int) {
        guard (1...240).contains(minutes) else { return }
        guard var run = data.activeRun, run.phase == .awaitingFocusDecision else { return }
        let start = Date()
        if run.completedFocusGoalSeconds == nil {
            run.completedFocusGoalSeconds = run.plannedFocusSeconds
        }
        run.extensionFocusSeconds = TimeInterval(minutes * 60)
        clock.refreshNow()
        run.phase = .focusing
        run.segmentStartedAt = start
        run.targetEndAt = start.addingTimeInterval(TimeInterval(minutes * 60))
        data.activeRun = run
        persist(invalidatingStatistics: false)
        scheduleCurrentNotification()
        if systemEffectsEnabled { WindowCoordinator.hideMainWindow() }
    }

    func beginRest() {
        guard var run = data.activeRun, run.phase == .awaitingFocusDecision else { return }
        run.restSeconds = TimeInterval(restMinutes * 60)
        let sessionID = recordFocusSession(run: run, completed: true, endedAt: Date(), includeZero: true)
        enterRest(closing: run, focusSessionID: sessionID)
        showToast(icon: "cup.and.saucer.fill", title: "休息调节已开始", subtitle: "离开屏幕，放松身心", tint: .green)
    }

    var recordedRestSeconds: TimeInterval {
        guard let run = data.activeRun else { return 0 }
        return data.sessions.first { $0.id == run.focusSessionID }?.restedSeconds
            ?? run.accumulatedRestSeconds ?? 0
    }

    func continueRest(minutes: Int) {
        guard (1...120).contains(minutes), var run = data.activeRun,
              run.phase == .awaitingRestDecision else { return }
        let record = data.sessions.first { $0.id == run.focusSessionID }
        run.accumulatedRestSeconds = run.accumulatedRestSeconds ?? record?.restedSeconds ?? run.restSeconds
        run.restSegments = record?.restSegments ?? run.restSegments
        let start = Date()
        run.phase = .resting
        run.restSeconds = TimeInterval(minutes * 60)
        run.segmentStartedAt = start
        run.targetEndAt = start.addingTimeInterval(run.restSeconds)
        run.pausedRemainingSeconds = 0
        clock.refreshNow()
        data.activeRun = run
        persist(invalidatingStatistics: false)
        scheduleCurrentNotification()
        if systemEffectsEnabled { WindowCoordinator.hideMainWindow() }
    }

    func finishWithoutRest() {
        guard let run = data.activeRun, run.phase == .awaitingFocusDecision else { return }
        _ = recordFocusSession(run: run, completed: true, endedAt: Date())
        data.activeRun = nil
        cancelTimerNotification()
        persist()
        triggerCelebration()
        showToast(
            icon: "checkmark.seal.fill",
            title: "本轮专注圆满达成",
            subtitle: run.extraFocusedSeconds > 0
                ? "\(run.areaName) · +额外完成 \(DurationText.readable(run.extraFocusedSeconds))"
                : "\(run.areaName) · 记录已入账",
            tint: Color.brand
        )
    }

    func startNextFocus() {
        guard data.activeRun?.phase == .awaitingRestDecision else { return }
        data.activeRun = nil
        startFocus()
        if systemEffectsEnabled { WindowCoordinator.hideMainWindow() }
    }

    func finishRest() {
        guard data.activeRun?.phase == .awaitingRestDecision else { return }
        data.activeRun = nil
        cancelTimerNotification()
        persist(invalidatingStatistics: false)
    }

    func stopFocusWithoutRest() {
        guard var run = data.activeRun else { return }
        if run.phase == .awaitingFocusDecision {
            finishWithoutRest()
            return
        }
        guard run.phase == .focusing || run.phase == .focusPaused else { return }
        let moment = Date()
        if run.phase == .focusing {
            run.accumulatedFocusSeconds += elapsedFocusSeconds(of: run, at: moment)
            appendSegment(&run.focusSegments, from: run.segmentStartedAt, until: moment, deadline: run.targetEndAt)
        }
        recordFocusSession(run: run, completed: run.hasCompletedFocusGoal, endedAt: moment, includeZero: true)
        data.activeRun = nil
        cancelTimerNotification()
        persist()
        showToast(
            icon: "stop.circle.fill",
            title: "专注已停止",
            subtitle: "\(run.areaName) · 记录已入账",
            tint: Color.brand
        )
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
            if finalRun.hasCompletedFocusGoal {
                finalRun.phase = .awaitingFocusDecision
                finalRun.pausedRemainingSeconds = 0
                data.activeRun = finalRun
                cancelTimerNotification()
                persist(invalidatingStatistics: false)
                showTimerPage()
                showToast(
                    icon: "checkmark.seal.fill",
                    title: finalRun.extraFocusedSeconds > 0 ? "额外专注已完成" : "本轮专注已完成",
                    subtitle: finalRun.extraFocusedSeconds > 0 ? "+额外完成 \(DurationText.readable(finalRun.extraFocusedSeconds))" : "原定目标已达成",
                    tint: .green
                )
                return
            }
            let sessionID = recordFocusSession(run: finalRun, completed: false, endedAt: Date(), includeZero: true)
            // Interrupting focus still leads into the rest that follows it.
            enterRest(closing: finalRun, focusSessionID: sessionID)
            return
        case .awaitingFocusDecision:
            beginRest()
            return
        case .resting, .restPaused:
            let moment = Date()
            recordRest(run: run, endedAt: moment)
            var finished = run
            finished.accumulatedRestSeconds = totalRestSeconds(for: run, at: moment)
            finished.restSegments = data.sessions.first { $0.id == run.focusSessionID }?.restSegments ?? run.restSegments
            finished.phase = .awaitingRestDecision
            finished.pausedRemainingSeconds = 0
            data.activeRun = finished
            cancelTimerNotification()
            persist()
            showTimerPage()
            return
        case .awaitingRestDecision, .idle:
            break
        }
        data.activeRun = nil
        cancelTimerNotification()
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
        next.accumulatedRestSeconds = 0
        data.activeRun = next
        persist()
        scheduleCurrentNotification()
        if systemEffectsEnabled { WindowCoordinator.hideMainWindow() }
    }

    func dailySessions(on day: Date) -> [FocusSession] {
        FocusStatistics.sessions(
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

    private func recoverExpiredTimerIfNeeded() {
        guard var run = data.activeRun, Date() >= run.targetEndAt else { return }
        switch run.phase {
        case .focusing:
            run.accumulatedFocusSeconds += max(0, run.targetEndAt.timeIntervalSince(run.segmentStartedAt))
            appendSegment(&run.focusSegments, from: run.segmentStartedAt, until: run.targetEndAt, deadline: run.targetEndAt)
            run.phase = .awaitingFocusDecision
            data.activeRun = run
            persist(invalidatingStatistics: false)
            showTimerPage()
            triggerCelebration()
            showToast(
                icon: "checkmark.seal.fill",
                title: run.completedFocusGoalSeconds != nil ? "额外专注完成！太棒了 🎉" : "专注时间到！太棒了 🎉",
                subtitle: run.extraFocusedSeconds > 0
                    ? "\(run.areaName) · +额外完成 \(DurationText.readable(run.extraFocusedSeconds))"
                    : "\(run.areaName) 专注圆满完成",
                tint: .orange
            )
        case .resting:
            recordRest(run: run, endedAt: run.targetEndAt)
            run.accumulatedRestSeconds = totalRestSeconds(for: run, at: run.targetEndAt)
            run.restSegments = data.sessions.first { $0.id == run.focusSessionID }?.restSegments ?? run.restSegments
            run.phase = .awaitingRestDecision
            data.activeRun = run
            persist()
            showTimerPage()
            showToast(
                icon: "sparkles",
                title: "休息结束",
                subtitle: "精力已充分恢复，随时开启下一轮",
                tint: .green
            )
        default:
            break
        }
    }

    private func showTimerPage() {
        selectedPage = .timer
        if systemEffectsEnabled { WindowCoordinator.showMainWindow() }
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
            projectID: run.projectID,
            projectName: run.projectName,
            projectColorHex: run.projectColorHex,
            startedAt: run.sessionStartedAt,
            endedAt: endedAt,
            focusedSeconds: run.accumulatedFocusSeconds,
            plannedSeconds: run.plannedFocusSeconds,
            completed: completed || run.hasCompletedFocusGoal,
            restedSeconds: 0,
            focusSegments: run.focusSegments,
            extraFocusedSeconds: run.hasCompletedFocusGoal ? run.extraFocusedSeconds : nil
        )
        data.sessions.append(session)
        return session.id
    }

    private func totalRestSeconds(for run: ActiveRun, at endedAt: Date) -> TimeInterval {
        let remaining = run.phase == .restPaused
            ? run.pausedRemainingSeconds
            : max(0, run.targetEndAt.timeIntervalSince(endedAt))
        return (run.accumulatedRestSeconds ?? 0) + min(run.restSeconds, max(0, run.restSeconds - remaining))
    }

    private func recordRest(run: ActiveRun, endedAt: Date) {
        guard let sessionID = run.focusSessionID,
              let index = data.sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        data.sessions[index].restedSeconds = totalRestSeconds(for: run, at: endedAt)
        var segments = run.restSegments
        if run.phase == .resting {
            appendSegment(&segments, from: run.segmentStartedAt, until: endedAt, deadline: run.targetEndAt)
        }
        data.sessions[index].restSegments = segments
    }

    private func normalizeSelection() {
        if let selected = data.selectedAreaID,
           let area = data.areas.first(where: { $0.id == selected }) {
            let activeProjects = area.projects.filter { !$0.isArchived }
            if let projID = data.selectedProjectID, activeProjects.contains(where: { $0.id == projID }) {
                return
            }
            data.selectedProjectID = activeProjects.first?.id
            return
        }

        data.selectedAreaID = data.areas.first?.id
        if let firstArea = data.areas.first {
            let activeProjects = firstArea.projects.filter { !$0.isArchived }
            data.selectedProjectID = activeProjects.first?.id
        } else {
            data.selectedProjectID = nil
        }
    }

    private func cancelTimerNotification() {
        if systemEffectsEnabled { NotificationService.cancelTimerNotification() }
    }

    private func scheduleCurrentNotification() {
        guard systemEffectsEnabled else { return }
        guard let run = data.activeRun else { return }
        let projectSuffix = (run.projectName?.isEmpty == false) ? "（\(run.projectName!)）" : ""
        switch run.phase {
        case .focusing:
            NotificationService.schedule(
                at: run.targetEndAt,
                title: "专注时间已到",
                body: "\(run.areaName)\(projectSuffix)的本轮专注已完成。"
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

    private func synchronizeClock() {
        clock.setRunning(phase == .focusing || phase == .resting)
    }

    func notifyAppearanceOrChartSettingChanged() {
        guard !isApplyingRemoteSync else { return }
        webDAVSync.notifyLocalDataDidChange()
    }

    private func currentSyncContext() -> SyncSnapshotContext {
        let ui = SyncUISettings(
            themeRawValue: theme.rawValue,
            areasChartGranularity: settingsStore.loadAreasChartGranularity(),
            statisticsChartGranularity: settingsStore.loadStatisticsChartGranularity()
        )
        return SyncSnapshotContext(
            appData: data,
            uiSettings: ui,
            canSync: loadFailureMessage == nil
        )
    }

    private func applySyncedPayload(_ payload: SyncDataPayload) {
        isApplyingRemoteSync = true
        defer { isApplyingRemoteSync = false }

        let (nextData, nextUI) = payload.applying(to: data)
        let prevDayStartHour = data.dayStartHour
        let wasShowingToday = Calendar.current.isDate(
            statisticsDate,
            inSameDayAs: FocusStatistics.ledgerDay(of: Date(), dayStartHour: prevDayStartHour)
        )

        data = nextData
        normalizeSelection()
        if wasShowingToday && data.dayStartHour != prevDayStartHour {
            statisticsDate = FocusStatistics.ledgerDay(of: Date(), dayStartHour: data.dayStartHour)
        }

        if let nextTheme = AppTheme(rawValue: nextUI.themeRawValue), nextTheme != theme {
            theme = nextTheme
        } else {
            settingsStore.saveThemeRawValue(nextUI.themeRawValue)
        }
        settingsStore.saveAreasChartGranularity(nextUI.areasChartGranularity)
        settingsStore.saveStatisticsChartGranularity(nextUI.statisticsChartGranularity)

        persist(invalidatingStatistics: true)
    }

    /// Only skip invalidation when history, areas and the day boundary are unchanged.
    private func persist(coalescing: Bool = false, invalidatingStatistics: Bool = true) {
        if invalidatingStatistics { statisticsCache.removeAll(keepingCapacity: true) }
        synchronizeClock()
        if let loadFailureMessage {
            errorMessage = loadFailureMessage
            return
        }
        dataWriter.save(data, immediately: !coalescing)
        if !isApplyingRemoteSync {
            webDAVSync.notifyLocalDataDidChange()
        }
    }

    // MARK: - Micro-Interactions & Delights

    func triggerCelebration() {
        confettiTrigger += 1
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    func showToast(icon: String, title: String, subtitle: String? = nil, tint: Color = Color.brand) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) {
            currentToast = ToastMessage(icon: icon, title: title, subtitle: subtitle, tint: tint)
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if self.currentToast?.title == title {
                withAnimation(.easeInOut(duration: 0.25)) {
                    self.currentToast = nil
                }
            }
        }
    }
}
