import Foundation

// MARK: - WebDAV Configuration

public struct WebDAVConfiguration: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var serverURL: String
    public var remoteDirectory: String
    public var username: String
    public var password: String
    public var syncOnLaunch: Bool
    public var autoSyncOnChange: Bool

    public init(
        isEnabled: Bool = false,
        serverURL: String = "",
        remoteDirectory: String = "FocusLedger",
        username: String = "",
        password: String = "",
        syncOnLaunch: Bool = true,
        autoSyncOnChange: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.serverURL = serverURL
        self.remoteDirectory = remoteDirectory
        self.username = username
        self.password = password
        self.syncOnLaunch = syncOnLaunch
        self.autoSyncOnChange = autoSyncOnChange
    }

    public var trimmed: WebDAVConfiguration {
        let trimmedDirectory = remoteDirectory
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return WebDAVConfiguration(
            isEnabled: isEnabled,
            serverURL: serverURL.trimmingCharacters(in: .whitespacesAndNewlines),
            remoteDirectory: trimmedDirectory.isEmpty ? "FocusLedger" : trimmedDirectory,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            syncOnLaunch: syncOnLaunch,
            autoSyncOnChange: autoSyncOnChange
        )
    }

    public var hasValidEndpoint: Bool {
        let clean = trimmed
        guard let url = URL(string: clean.serverURL),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return false
        }
        let segments = clean.remoteDirectory.split(separator: "/").map(String.init)
        return !segments.contains("..") && !segments.contains(".")
    }

    public var isConfigured: Bool {
        let clean = trimmed
        return hasValidEndpoint && !clean.username.isEmpty && !clean.password.isEmpty
    }
}

public protocol WebDAVConfigStoring: Sendable {
    func load() throws -> WebDAVConfiguration
    func save(_ config: WebDAVConfiguration) throws
}

public struct JSONWebDAVConfigStore: WebDAVConfigStoring, Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            self.fileURL = JSONWebDAVConfigStore.defaultDirectoryURL
                .appendingPathComponent("webdav-config.json")
        }
    }

    public static var defaultDirectoryURL: URL {
        let baseURL = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!
        return baseURL.appendingPathComponent("FocusLedger", isDirectory: true)
    }

    public func load() throws -> WebDAVConfiguration {
        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode(WebDAVConfiguration.self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return WebDAVConfiguration()
        }
    }

    public func save(_ config: WebDAVConfiguration) throws {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: fileURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}

// MARK: - Sync Snapshot & Metadata

public struct SyncSettingsSnapshot: Codable, Equatable, Sendable {
    public var selectedAreaID: UUID?
    public var selectedProjectID: UUID?
    public var focusMinutes: Int
    public var restMinutes: Int
    public var dayStartHour: Int
    public var focusMinutePresets: [Int]
    public var restMinutePresets: [Int]
    public var extraFocusMinutePresets: [Int]
    public var themeRawValue: String
    public var areasChartGranularity: ChartGranularity
    public var statisticsChartGranularity: ChartGranularity

    public init(
        selectedAreaID: UUID? = nil,
        selectedProjectID: UUID? = nil,
        focusMinutes: Int = 50,
        restMinutes: Int = 10,
        dayStartHour: Int = DayBoundary.defaultStartHour,
        focusMinutePresets: [Int] = [25, 45, 50, 60, 90],
        restMinutePresets: [Int] = [5, 10, 15, 20],
        extraFocusMinutePresets: [Int] = [5],
        themeRawValue: String = "system",
        areasChartGranularity: ChartGranularity = .overview,
        statisticsChartGranularity: ChartGranularity = .overview
    ) {
        self.selectedAreaID = selectedAreaID
        self.selectedProjectID = selectedProjectID
        self.focusMinutes = focusMinutes
        self.restMinutes = restMinutes
        self.dayStartHour = DayBoundary.clamp(dayStartHour)
        self.focusMinutePresets = focusMinutePresets
        self.restMinutePresets = restMinutePresets
        self.extraFocusMinutePresets = extraFocusMinutePresets
        self.themeRawValue = themeRawValue
        self.areasChartGranularity = areasChartGranularity
        self.statisticsChartGranularity = statisticsChartGranularity
    }

    public init(appData: AppData, uiSettings: SyncUISettings) {
        self.init(
            selectedAreaID: appData.selectedAreaID,
            selectedProjectID: appData.selectedProjectID,
            focusMinutes: appData.focusMinutes,
            restMinutes: appData.restMinutes,
            dayStartHour: appData.dayStartHour,
            focusMinutePresets: appData.focusMinutePresets,
            restMinutePresets: appData.restMinutePresets,
            extraFocusMinutePresets: appData.extraFocusMinutePresets,
            themeRawValue: uiSettings.themeRawValue,
            areasChartGranularity: uiSettings.areasChartGranularity,
            statisticsChartGranularity: uiSettings.statisticsChartGranularity
        )
    }

    public static let defaults = SyncSettingsSnapshot()
}

public struct SyncUISettings: Codable, Equatable, Sendable {
    public var themeRawValue: String
    public var areasChartGranularity: ChartGranularity
    public var statisticsChartGranularity: ChartGranularity

    public init(
        themeRawValue: String = "system",
        areasChartGranularity: ChartGranularity = .overview,
        statisticsChartGranularity: ChartGranularity = .overview
    ) {
        self.themeRawValue = themeRawValue
        self.areasChartGranularity = areasChartGranularity
        self.statisticsChartGranularity = statisticsChartGranularity
    }
}

public struct SyncSettingsTimestamps: Codable, Equatable, Sendable {
    public var selectedAreaID: Date?
    public var selectedProjectID: Date?
    public var focusMinutes: Date?
    public var restMinutes: Date?
    public var dayStartHour: Date?
    public var focusMinutePresets: Date?
    public var restMinutePresets: Date?
    public var extraFocusMinutePresets: Date?
    public var themeRawValue: Date?
    public var areasChartGranularity: Date?
    public var statisticsChartGranularity: Date?

    public init(
        selectedAreaID: Date? = nil,
        selectedProjectID: Date? = nil,
        focusMinutes: Date? = nil,
        restMinutes: Date? = nil,
        dayStartHour: Date? = nil,
        focusMinutePresets: Date? = nil,
        restMinutePresets: Date? = nil,
        extraFocusMinutePresets: Date? = nil,
        themeRawValue: Date? = nil,
        areasChartGranularity: Date? = nil,
        statisticsChartGranularity: Date? = nil
    ) {
        self.selectedAreaID = selectedAreaID
        self.selectedProjectID = selectedProjectID
        self.focusMinutes = focusMinutes
        self.restMinutes = restMinutes
        self.dayStartHour = dayStartHour
        self.focusMinutePresets = focusMinutePresets
        self.restMinutePresets = restMinutePresets
        self.extraFocusMinutePresets = extraFocusMinutePresets
        self.themeRawValue = themeRawValue
        self.areasChartGranularity = areasChartGranularity
        self.statisticsChartGranularity = statisticsChartGranularity
    }
}

public struct SyncDataPayload: Codable, Equatable, Sendable {
    public var areas: [FocusArea]
    public var sessions: [FocusSession]
    public var colorGroups: [ColorGroupCard]
    public var settings: SyncSettingsSnapshot

    public init(
        areas: [FocusArea] = [],
        sessions: [FocusSession] = [],
        colorGroups: [ColorGroupCard] = ColorGroupCard.defaults,
        settings: SyncSettingsSnapshot = .defaults
    ) {
        self.areas = areas
        self.sessions = sessions
        self.colorGroups = colorGroups
        self.settings = settings
    }

    public init(appData: AppData, uiSettings: SyncUISettings) {
        self.areas = appData.areas
        self.sessions = appData.sessions
        self.colorGroups = appData.colorGroups
        self.settings = SyncSettingsSnapshot(appData: appData, uiSettings: uiSettings)
    }

    public func applying(to currentAppData: AppData) -> (appData: AppData, uiSettings: SyncUISettings) {
        var next = currentAppData
        next.areas = areas
        next.sessions = sessions
        next.colorGroups = colorGroups
        next.selectedAreaID = settings.selectedAreaID
        next.selectedProjectID = settings.selectedProjectID
        next.focusMinutes = settings.focusMinutes
        next.restMinutes = settings.restMinutes
        next.dayStartHour = DayBoundary.clamp(settings.dayStartHour)
        next.focusMinutePresets = settings.focusMinutePresets
        next.restMinutePresets = settings.restMinutePresets
        next.extraFocusMinutePresets = settings.extraFocusMinutePresets
        let ui = SyncUISettings(
            themeRawValue: settings.themeRawValue,
            areasChartGranularity: settings.areasChartGranularity,
            statisticsChartGranularity: settings.statisticsChartGranularity
        )
        return (next, ui)
    }
}

public struct SyncMetadata: Codable, Equatable, Sendable {
    public var areaUpdatedAt: [UUID: Date]
    public var projectUpdatedAt: [UUID: Date]
    public var sessionUpdatedAt: [UUID: Date]
    public var colorGroupUpdatedAt: [UUID: Date]
    public var deletedAreas: [UUID: Date]
    public var deletedProjects: [UUID: Date]
    public var deletedSessions: [UUID: Date]
    public var deletedColorGroups: [UUID: Date]
    public var settingsUpdatedAt: SyncSettingsTimestamps

    public init(
        areaUpdatedAt: [UUID: Date] = [:],
        projectUpdatedAt: [UUID: Date] = [:],
        sessionUpdatedAt: [UUID: Date] = [:],
        colorGroupUpdatedAt: [UUID: Date] = [:],
        deletedAreas: [UUID: Date] = [:],
        deletedProjects: [UUID: Date] = [:],
        deletedSessions: [UUID: Date] = [:],
        deletedColorGroups: [UUID: Date] = [:],
        settingsUpdatedAt: SyncSettingsTimestamps = SyncSettingsTimestamps()
    ) {
        self.areaUpdatedAt = areaUpdatedAt
        self.projectUpdatedAt = projectUpdatedAt
        self.sessionUpdatedAt = sessionUpdatedAt
        self.colorGroupUpdatedAt = colorGroupUpdatedAt
        self.deletedAreas = deletedAreas
        self.deletedProjects = deletedProjects
        self.deletedSessions = deletedSessions
        self.deletedColorGroups = deletedColorGroups
        self.settingsUpdatedAt = settingsUpdatedAt
    }
}

/// Remote JSON document stored on the WebDAV server.
public struct SyncEnvelope: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var updatedAt: Date
    public var updatedByDeviceID: UUID
    public var payload: SyncDataPayload
    public var metadata: SyncMetadata

    public init(
        schemaVersion: Int = SyncEnvelope.currentSchemaVersion,
        updatedAt: Date,
        updatedByDeviceID: UUID,
        payload: SyncDataPayload,
        metadata: SyncMetadata
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.updatedByDeviceID = updatedByDeviceID
        self.payload = payload
        self.metadata = metadata
    }
}

/// Local-only sync tracking state persisted alongside focus-data.json.
public struct SyncLocalState: Codable, Equatable, Sendable {
    public var deviceID: UUID
    public var metadata: SyncMetadata
    public var lastKnownPayload: SyncDataPayload?
    public var lastSyncedAt: Date?
    public var lastRemoteETag: String?
    public var lastRemoteRevision: String?

    public init(
        deviceID: UUID = UUID(),
        metadata: SyncMetadata = SyncMetadata(),
        lastKnownPayload: SyncDataPayload? = nil,
        lastSyncedAt: Date? = nil,
        lastRemoteETag: String? = nil,
        lastRemoteRevision: String? = nil
    ) {
        self.deviceID = deviceID
        self.metadata = metadata
        self.lastKnownPayload = lastKnownPayload
        self.lastSyncedAt = lastSyncedAt
        self.lastRemoteETag = lastRemoteETag
        self.lastRemoteRevision = lastRemoteRevision
    }
}

public protocol SyncStateStoring: Sendable {
    func load() throws -> SyncLocalState
    func save(_ state: SyncLocalState) throws
}

public struct JSONSyncStateStore: SyncStateStoring, Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            self.fileURL = JSONWebDAVConfigStore.defaultDirectoryURL
                .appendingPathComponent("webdav-sync-state.json")
        }
    }

    public func load() throws -> SyncLocalState {
        do {
            let data = try Data(contentsOf: fileURL)
            return try SyncJSONCoding.decoder.decode(SyncLocalState.self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return SyncLocalState()
        }
    }

    public func save(_ state: SyncLocalState) throws {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try SyncJSONCoding.encoder.encode(state)
        try data.write(to: fileURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}

public enum SyncJSONCoding {
    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }

    /// Encodes a `SyncEnvelope` into a compact zlib+base64 JSON wrapper to minimize WebDAV bandwidth.
    public static func encodeWireEnvelope(_ envelope: SyncEnvelope) throws -> Data {
        let rawJSON = try encoder.encode(envelope)
        let compressed = try (rawJSON as NSData).compressed(using: .zlib) as Data
        let wrapper = CompressedEnvelopeWrapper(
            schemaVersion: envelope.schemaVersion,
            encoding: "zlib-base64",
            data: compressed.base64EncodedString()
        )
        return try encoder.encode(wrapper)
    }

    /// Decodes either the compact compressed wrapper or a legacy plain `SyncEnvelope` JSON.
    public static func decodeWireEnvelope(from data: Data) throws -> SyncEnvelope {
        if let wrapper = try? decoder.decode(CompressedEnvelopeWrapper.self, from: data),
           wrapper.encoding == "zlib-base64",
           let compressedData = Data(base64Encoded: wrapper.data) {
            let decompressed = try (compressedData as NSData).decompressed(using: .zlib) as Data
            return try decoder.decode(SyncEnvelope.self, from: decompressed)
        }
        return try decoder.decode(SyncEnvelope.self, from: data)
    }
}

private struct CompressedEnvelopeWrapper: Codable {
    let schemaVersion: Int
    let encoding: String
    let data: String
}
