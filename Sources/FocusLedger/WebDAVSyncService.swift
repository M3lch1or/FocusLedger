import FocusLedgerCore
import Foundation

// MARK: - App Settings Storage Abstraction

protocol AppSettingsStoring: Sendable {
    func loadThemeRawValue() -> String
    func saveThemeRawValue(_ value: String)
    func loadAreasChartGranularity() -> ChartGranularity
    func saveAreasChartGranularity(_ value: ChartGranularity)
    func loadStatisticsChartGranularity() -> ChartGranularity
    func saveStatisticsChartGranularity(_ value: ChartGranularity)
}

struct UserDefaultsAppSettingsStore: AppSettingsStoring, @unchecked Sendable {
    static let themeKey = "focusledger.appearance.theme"
    static let areasGranularityKey = "areasChartGranularity"
    static let statisticsGranularityKey = "statisticsChartGranularity"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadThemeRawValue() -> String {
        defaults.string(forKey: Self.themeKey) ?? "system"
    }

    func saveThemeRawValue(_ value: String) {
        defaults.set(value, forKey: Self.themeKey)
    }

    func loadAreasChartGranularity() -> ChartGranularity {
        defaults.string(forKey: Self.areasGranularityKey)
            .flatMap(ChartGranularity.init(rawValue:)) ?? .overview
    }

    func saveAreasChartGranularity(_ value: ChartGranularity) {
        defaults.set(value.rawValue, forKey: Self.areasGranularityKey)
    }

    func loadStatisticsChartGranularity() -> ChartGranularity {
        defaults.string(forKey: Self.statisticsGranularityKey)
            .flatMap(ChartGranularity.init(rawValue:)) ?? .overview
    }

    func saveStatisticsChartGranularity(_ value: ChartGranularity) {
        defaults.set(value.rawValue, forKey: Self.statisticsGranularityKey)
    }
}

final class InMemoryAppSettingsStore: AppSettingsStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var themeRawValue = "system"
    private var areasGranularity: ChartGranularity = .overview
    private var statisticsGranularity: ChartGranularity = .overview

    func loadThemeRawValue() -> String {
        lock.withLock { themeRawValue }
    }

    func saveThemeRawValue(_ value: String) {
        lock.withLock { themeRawValue = value }
    }

    func loadAreasChartGranularity() -> ChartGranularity {
        lock.withLock { areasGranularity }
    }

    func saveAreasChartGranularity(_ value: ChartGranularity) {
        lock.withLock { areasGranularity = value }
    }

    func loadStatisticsChartGranularity() -> ChartGranularity {
        lock.withLock { statisticsGranularity }
    }

    func saveStatisticsChartGranularity(_ value: ChartGranularity) {
        lock.withLock { statisticsGranularity = value }
    }
}

final class InMemoryWebDAVConfigStore: WebDAVConfigStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var configuration = WebDAVConfiguration()

    func load() throws -> WebDAVConfiguration {
        lock.withLock { configuration }
    }

    func save(_ config: WebDAVConfiguration) throws {
        lock.withLock { configuration = config }
    }
}

final class InMemorySyncStateStore: SyncStateStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var state = SyncLocalState()

    func load() throws -> SyncLocalState {
        lock.withLock { state }
    }

    func save(_ state: SyncLocalState) throws {
        lock.withLock { self.state = state }
    }
}

// MARK: - Sync Status & Coordinator

enum WebDAVSyncStatus: Equatable {
    case disabled
    case idle
    case syncing
    case succeeded(Date)
    case failed(String)

    var isSyncing: Bool {
        if case .syncing = self { return true }
        return false
    }
}

struct WebDAVConnectionFeedback: Equatable {
    let isSuccess: Bool
    let message: String
    let testedAt: Date
}

enum WebDAVSyncTrigger {
    case automatic
    case manual
}

struct SyncSnapshotContext {
    let appData: AppData
    let uiSettings: SyncUISettings
    let canSync: Bool

    var payload: SyncDataPayload {
        SyncDataPayload(appData: appData, uiSettings: uiSettings)
    }
}

@MainActor
final class WebDAVSyncService: ObservableObject {
    @Published private(set) var configuration: WebDAVConfiguration
    @Published private(set) var status: WebDAVSyncStatus
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var isTestingConnection = false
    @Published private(set) var connectionFeedback: WebDAVConnectionFeedback?

    private let configStore: any WebDAVConfigStoring
    private let stateStore: any SyncStateStoring
    private let client: WebDAVClient
    private let now: @Sendable () -> Date
    private let autoSyncDebounceNanoseconds: UInt64
    private let foregroundThrottleSeconds: TimeInterval

    private var localState: SyncLocalState
    private var snapshotProvider: (() -> SyncSnapshotContext)?
    private var applyMergedPayload: ((SyncDataPayload) -> Void)?
    private var debounceTask: Task<Void, Never>?
    private var activeSyncTask: Task<Bool, Never>?
    private var hasPendingResync = false
    private var lastSyncAttemptAt: Date?

    init(
        configStore: any WebDAVConfigStoring = JSONWebDAVConfigStore(),
        stateStore: any SyncStateStoring = JSONSyncStateStore(),
        client: WebDAVClient = WebDAVClient(),
        autoSyncDebounceNanoseconds: UInt64 = 2_000_000_000,
        foregroundThrottleSeconds: TimeInterval = 60,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.configStore = configStore
        self.stateStore = stateStore
        self.client = client
        self.autoSyncDebounceNanoseconds = autoSyncDebounceNanoseconds
        self.foregroundThrottleSeconds = foregroundThrottleSeconds
        self.now = now

        let loadedConfig = (try? configStore.load()) ?? WebDAVConfiguration()
        let loadedState = (try? stateStore.load()) ?? SyncLocalState()
        self.configuration = loadedConfig
        self.localState = loadedState
        self.lastSyncedAt = loadedState.lastSyncedAt

        if !loadedConfig.isEnabled {
            self.status = .disabled
        } else if let lastSyncedAt = loadedState.lastSyncedAt {
            self.status = .succeeded(lastSyncedAt)
        } else {
            self.status = .idle
        }
    }

    func bind(
        snapshotProvider: @escaping () -> SyncSnapshotContext,
        applyMergedPayload: @escaping (SyncDataPayload) -> Void
    ) {
        self.snapshotProvider = snapshotProvider
        self.applyMergedPayload = applyMergedPayload
    }

    @discardableResult
    func saveConfiguration(_ newConfig: WebDAVConfiguration) -> Bool {
        let clean = newConfig.trimmed
        do {
            try configStore.save(clean)
            configuration = clean
            if !clean.isEnabled {
                debounceTask?.cancel()
                debounceTask = nil
                if !status.isSyncing {
                    status = .disabled
                }
            } else if case .disabled = status {
                status = lastSyncedAt.map { .succeeded($0) } ?? .idle
            }
            return true
        } catch {
            status = .failed("无法保存 WebDAV 配置：\(error.localizedDescription)")
            return false
        }
    }

    func testConnection(using candidateConfig: WebDAVConfiguration? = nil) async -> Bool {
        let targetConfig = (candidateConfig ?? configuration).trimmed
        isTestingConnection = true
        defer { isTestingConnection = false }

        do {
            try await client.testConnection(config: targetConfig)
            connectionFeedback = WebDAVConnectionFeedback(
                isSuccess: true,
                message: "连接成功，远程目录可用。",
                testedAt: now()
            )
            return true
        } catch {
            connectionFeedback = WebDAVConnectionFeedback(
                isSuccess: false,
                message: error.localizedDescription,
                testedAt: now()
            )
            return false
        }
    }

    func notifyLocalDataDidChange() {
        guard configuration.isEnabled,
              configuration.isConfigured,
              configuration.autoSyncOnChange else {
            return
        }

        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(nanoseconds: autoSyncDebounceNanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            guard let context = snapshotProvider?(), context.canSync else { return }
            // Skip network round-trip on live-timer-only writes (e.g. start/pause/resume)
            // when synced payload has not changed since the last completed sync.
            if localState.lastSyncedAt != nil, localState.lastKnownPayload == context.payload {
                return
            }
            _ = await syncNow(trigger: .automatic)
        }
    }

    func syncIfNeededOnForeground() {
        guard configuration.isEnabled,
              configuration.isConfigured,
              configuration.syncOnLaunch else {
            return
        }
        if let lastSyncAttemptAt, now().timeIntervalSince(lastSyncAttemptAt) < foregroundThrottleSeconds {
            return
        }
        Task { @MainActor [weak self] in
            _ = await self?.syncNow(trigger: .automatic)
        }
    }

    @discardableResult
    func syncNow(trigger: WebDAVSyncTrigger = .manual) async -> Bool {
        debounceTask?.cancel()
        debounceTask = nil

        if let activeSyncTask {
            hasPendingResync = true
            return await activeSyncTask.value
        }

        let task = Task<Bool, Never> { @MainActor [weak self] in
            guard let self else { return false }
            return await performSyncLoop(trigger: trigger)
        }
        activeSyncTask = task
        let result = await task.value
        activeSyncTask = nil

        if hasPendingResync {
            hasPendingResync = false
            return await syncNow(trigger: trigger)
        }
        return result
    }

    // MARK: - Sync Execution

    private func performSyncLoop(trigger: WebDAVSyncTrigger) async -> Bool {
        let config = configuration.trimmed
        if trigger == .automatic {
            guard config.isEnabled, config.isConfigured else { return false }
        } else {
            guard config.isConfigured else {
                status = .failed("请先填写完整的 WebDAV 服务器地址、用户名和密码。")
                return false
            }
        }

        guard let snapshotProvider, let applyMergedPayload else { return false }
        let initialContext = snapshotProvider()
        guard initialContext.canSync else {
            if trigger == .manual {
                status = .failed("本地数据尚未正常加载，为保护原数据已暂停同步。")
            }
            return false
        }

        lastSyncAttemptAt = now()
        status = .syncing

        let maxAttempts = 3
        for attempt in 1...maxAttempts {
            do {
                let contextBeforeNetwork = snapshotProvider()
                guard contextBeforeNetwork.canSync else { return false }

                let localPayloadBefore = contextBeforeNetwork.payload
                SyncMergeEngine.reconcileLocalChanges(
                    currentPayload: localPayloadBefore,
                    into: &localState,
                    now: now()
                )
                try? stateStore.save(localState)

                let metadataProbe = try await client.fetchRemoteMetadata(config: config)

                let remote: RemoteSnapshotResult?
                let mergeResult: SyncMergeResult
                var remoteExisted = false
                var expectedETag: String?
                var observedRevision: String?

                switch metadataProbe {
                case .notFound:
                    remote = nil
                    mergeResult = SyncMergeEngine.merge(
                        localPayload: localPayloadBefore,
                        localMetadata: localState.metadata,
                        remoteEnvelope: nil,
                        now: now()
                    )
                case .exists(let revision, let httpETag)
                    where revision == localState.lastRemoteRevision
                    && localState.lastKnownPayload != nil:
                    // Remote snapshot has not changed since our last sync; skip downloading it.
                    remote = nil
                    remoteExisted = true
                    expectedETag = httpETag ?? localState.lastRemoteETag
                    observedRevision = revision
                    let hasLocalChanges = localPayloadBefore != localState.lastKnownPayload
                    mergeResult = SyncMergeResult(
                        mergedPayload: localPayloadBefore,
                        mergedMetadata: localState.metadata,
                        shouldApplyToLocal: false,
                        shouldUploadRemote: hasLocalChanges
                    )
                case .exists(let revision, _):
                    observedRevision = revision
                    remote = try await client.fetchSnapshot(config: config)
                    remoteExisted = remote != nil
                    expectedETag = remote?.eTag
                    mergeResult = SyncMergeEngine.merge(
                        localPayload: localPayloadBefore,
                        localMetadata: localState.metadata,
                        remoteEnvelope: remote?.envelope,
                        now: now()
                    )
                case .unsupported:
                    remote = try await client.fetchSnapshot(config: config)
                    remoteExisted = remote != nil
                    expectedETag = remote?.eTag
                    observedRevision = remote?.eTag
                    mergeResult = SyncMergeEngine.merge(
                        localPayload: localPayloadBefore,
                        localMetadata: localState.metadata,
                        remoteEnvelope: remote?.envelope,
                        now: now()
                    )
                }

                var nextETag = expectedETag
                var nextRevision = observedRevision
                if mergeResult.shouldUploadRemote {
                    let envelope = SyncEnvelope(
                        updatedAt: now(),
                        updatedByDeviceID: localState.deviceID,
                        payload: mergeResult.mergedPayload,
                        metadata: mergeResult.mergedMetadata
                    )
                    nextETag = try await client.uploadSnapshot(
                        envelope,
                        expectedETag: expectedETag,
                        remoteExisted: remoteExisted,
                        config: config
                    )
                    if let nextETag, !nextETag.isEmpty {
                        nextRevision = nextETag
                    } else if case .exists(let postUploadRevision, _) = try? await client.fetchRemoteMetadata(config: config) {
                        nextRevision = postUploadRevision
                    } else {
                        nextRevision = nil
                    }
                }

                // Re-check whether local edits occurred while the network calls were in flight.
                let contextAfterNetwork = snapshotProvider()
                if contextAfterNetwork.payload != localPayloadBefore {
                    SyncMergeEngine.reconcileLocalChanges(
                        currentPayload: contextAfterNetwork.payload,
                        into: &localState,
                        now: now()
                    )
                    try? stateStore.save(localState)
                    if attempt < maxAttempts {
                        continue
                    }
                    throw WebDAVError.conflictRetryExhausted
                }

                if mergeResult.shouldApplyToLocal {
                    localState.lastKnownPayload = mergeResult.mergedPayload
                    applyMergedPayload(mergeResult.mergedPayload)
                } else {
                    localState.lastKnownPayload = localPayloadBefore
                }

                let completedAt = now()
                localState.metadata = mergeResult.mergedMetadata
                localState.lastSyncedAt = completedAt
                localState.lastRemoteETag = nextETag
                localState.lastRemoteRevision = nextRevision
                try stateStore.save(localState)

                lastSyncedAt = completedAt
                status = .succeeded(completedAt)
                return true
            } catch WebDAVError.preconditionFailed {
                if attempt == maxAttempts {
                    status = .failed(WebDAVError.conflictRetryExhausted.localizedDescription)
                    return false
                }
                continue
            } catch {
                status = .failed(error.localizedDescription)
                return false
            }
        }

        status = .failed(WebDAVError.conflictRetryExhausted.localizedDescription)
        return false
    }
}
