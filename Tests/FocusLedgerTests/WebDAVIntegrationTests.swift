import FocusLedgerCore
import Foundation
import Testing
@testable import FocusLedger

// Reuse a self-contained in-memory WebDAV server transport for AppModel end-to-end sync tests.
private final class InMemoryWebDAVServerTransport: WebDAVHTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var collections: Set<String> = ["/dav/"]
    private var files: [String: (data: Data, eTag: String)] = [:]
    private(set) var getCount = 0
    private var counter = 0
    var omitPutETagHeader = false
    var failNextUploadWith412AndUpdateRemote: (@Sendable () -> SyncEnvelope)?

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let method = request.httpMethod ?? "GET"
        let headers = request.allHTTPHeaderFields ?? [:]
        let dirPath = url.path.hasSuffix("/") ? url.path : url.path + "/"

        return lock.withLock {
            switch method {
            case "PROPFIND":
                if let entry = files[url.path] {
                    let xml = """
                    <?xml version="1.0" encoding="UTF-8"?>
                    <d:multistatus xmlns:d="DAV:">
                      <d:response>
                        <d:propstat>
                          <d:prop>
                            <d:getetag>\(entry.eTag.trimmingCharacters(in: CharacterSet(charactersIn: "\"")))</d:getetag>
                          </d:prop>
                        </d:propstat>
                      </d:response>
                    </d:multistatus>
                    """
                    return (Data(xml.utf8), makeResponse(url, status: 207))
                }
                return (Data(), makeResponse(url, status: collections.contains(dirPath) ? 207 : 404))
            case "MKCOL":
                collections.insert(dirPath)
                return (Data(), makeResponse(url, status: 201))
            case "GET":
                getCount += 1
                guard let entry = files[url.path] else {
                    return (Data(), makeResponse(url, status: 404))
                }
                return (entry.data, makeResponse(url, status: 200, headers: ["ETag": entry.eTag]))
            case "PUT":
                let parent = url.deletingLastPathComponent().path
                let normalizedParent = parent.hasSuffix("/") ? parent : parent + "/"
                guard collections.contains(normalizedParent) else {
                    return (Data(), makeResponse(url, status: 409))
                }

                if let hook = failNextUploadWith412AndUpdateRemote {
                    failNextUploadWith412AndUpdateRemote = nil
                    let updated = hook()
                    let encoded = try! SyncJSONCoding.encodeWireEnvelope(updated)
                    counter += 1
                    files[url.path] = (encoded, "\"etag-\(counter)\"")
                    return (Data(), makeResponse(url, status: 412))
                }

                if headers["If-None-Match"] == "*", files[url.path] != nil {
                    return (Data(), makeResponse(url, status: 412))
                }
                if let ifMatch = headers["If-Match"], files[url.path]?.eTag != ifMatch {
                    return (Data(), makeResponse(url, status: 412))
                }

                counter += 1
                let newETag = "\"etag-\(counter)\""
                files[url.path] = (request.httpBody ?? Data(), newETag)
                let respHeaders = omitPutETagHeader ? [:] : ["ETag": newETag]
                return (Data(), makeResponse(url, status: 201, headers: respHeaders))
            default:
                return (Data(), makeResponse(url, status: 405))
            }
        }
    }

    private func makeResponse(_ url: URL, status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }
}

private func makeEnabledWebDAVConfig() -> WebDAVConfiguration {
    WebDAVConfiguration(
        isEnabled: true,
        serverURL: "https://dav.example.com/dav",
        remoteDirectory: "FocusLedger",
        username: "alice",
        password: "secret",
        syncOnLaunch: false,
        autoSyncOnChange: true
    )
}

@Test @MainActor func twoAppModelsSyncSettingsAndFocusHistoryBidirectionally() async throws {
    let folderA = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let folderB = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
        try? FileManager.default.removeItem(at: folderA)
        try? FileManager.default.removeItem(at: folderB)
    }

    let server = InMemoryWebDAVServerTransport()
    let settingsA = InMemoryAppSettingsStore()
    let settingsB = InMemoryAppSettingsStore()

    let modelA = AppModel(
        store: JSONAppDataStore(fileURL: folderA.appendingPathComponent("data.json")),
        systemEffectsEnabled: false,
        webDAVClient: WebDAVClient(transport: server),
        settingsStore: settingsA,
        autoSyncDebounceNanoseconds: 20_000_000
    )
    let modelB = AppModel(
        store: JSONAppDataStore(fileURL: folderB.appendingPathComponent("data.json")),
        systemEffectsEnabled: false,
        webDAVClient: WebDAVClient(transport: server),
        settingsStore: settingsB,
        autoSyncDebounceNanoseconds: 20_000_000
    )

    #expect(modelA.webDAVSync.saveConfiguration(makeEnabledWebDAVConfig()))
    #expect(modelB.webDAVSync.saveConfiguration(makeEnabledWebDAVConfig()))

    // Device A configures settings, area, project, and session
    modelA.dayStartHour = 6
    modelA.focusMinutes = 40
    modelA.theme = .dark
    settingsA.saveAreasChartGranularity(.detailed)
    settingsA.saveStatisticsChartGranularity(.detailed)
    modelA.addArea(name: "Research", colorHex: "#0A84FF")
    let areaA = try #require(modelA.areas.first)
    modelA.addProject(toAreaID: areaA.id, name: "Paper", colorHex: "#FF9F0A")
    let now = Date(timeIntervalSince1970: 1_796_000_000)
    modelA.addManualSession(
        area: areaA,
        project: modelA.areas[0].projects.first,
        startedAt: now,
        endedAt: now.addingTimeInterval(1500)
    )
    modelA.flushPendingSaves()

    // Wait briefly for debounced auto-sync from A
    try await Task.sleep(for: .milliseconds(120))
    #expect(modelA.webDAVSync.lastSyncedAt != nil)

    // Device B starts an active local timer that must NOT be wiped by sync
    let localTempArea = FocusArea(name: "Local Temp", colorHex: "#30D158")
    modelB.addArea(name: localTempArea.name, colorHex: localTempArea.colorHex)
    modelB.addProject(toAreaID: modelB.areas[0].id, name: "Local Task", colorHex: "#0A84FF")
    modelB.startFocus()
    let activeBeforeSync = try #require(modelB.activeRun)

    #expect(await modelB.webDAVSync.syncNow(trigger: .manual))

    // Device B received A's area, session, and UI/app settings, while keeping its own local area & active timer
    #expect(modelB.dayStartHour == 6)
    #expect(modelB.focusMinutes == 40)
    #expect(modelB.theme == .dark)
    #expect(settingsB.loadAreasChartGranularity() == .detailed)
    #expect(settingsB.loadStatisticsChartGranularity() == .detailed)
    #expect(modelB.areas.contains { $0.name == "Research" })
    #expect(modelB.areas.contains { $0.name == "Local Temp" })
    #expect(modelB.sessions.count == 1)
    #expect(modelB.activeRun == activeBeforeSync)

    // Device A deletes the session and syncs -> Device B pulls deletion and deletes it locally
    let syncedSessionID = try #require(modelA.sessions.first?.id)
    modelA.deleteSession(id: syncedSessionID)
    modelA.flushPendingSaves()
    #expect(await modelA.webDAVSync.syncNow(trigger: .manual))
    #expect(await modelB.webDAVSync.syncNow(trigger: .manual))
    #expect(modelB.sessions.isEmpty)

    modelB.clock.setRunning(false)
    modelA.flushPendingSaves()
    modelB.flushPendingSaves()
}

@Test @MainActor func webDAVSyncRecoversFromPreconditionConflictAndProtectsCorruptLocalStore() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let server = InMemoryWebDAVServerTransport()
    let model = AppModel(
        store: JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json")),
        systemEffectsEnabled: false,
        webDAVClient: WebDAVClient(transport: server),
        settingsStore: InMemoryAppSettingsStore()
    )
    #expect(model.webDAVSync.saveConfiguration(makeEnabledWebDAVConfig()))

    model.addArea(name: "Coding", colorHex: "#0A84FF")
    model.flushPendingSaves()
    #expect(await model.webDAVSync.syncNow(trigger: .manual))

    // Next PUT gets a 412 while another device uploads a session concurrently; sync must retry & merge both!
    let remoteSession = FocusSession(
        areaID: model.areas[0].id,
        areaName: "Coding",
        areaColorHex: "#0A84FF",
        startedAt: Date(timeIntervalSince1970: 1_796_010_000),
        endedAt: Date(timeIntervalSince1970: 1_796_011_800),
        focusedSeconds: 1800,
        plannedSeconds: 1800,
        completed: true
    )
    let concurrentRemotePayload = SyncDataPayload(
        areas: model.areas,
        sessions: [remoteSession],
        colorGroups: model.colorGroups,
        settings: SyncSettingsSnapshot(appData: model.data, uiSettings: SyncUISettings())
    )
    var remoteState = SyncLocalState()
    SyncMergeEngine.reconcileLocalChanges(
        currentPayload: concurrentRemotePayload,
        into: &remoteState,
        now: Date(timeIntervalSince1970: 1_796_012_000)
    )
    let snapshotState = remoteState
    server.failNextUploadWith412AndUpdateRemote = {
        SyncEnvelope(
            updatedAt: Date(timeIntervalSince1970: 1_796_012_000),
            updatedByDeviceID: snapshotState.deviceID,
            payload: concurrentRemotePayload,
            metadata: snapshotState.metadata
        )
    }

    model.dayStartHour = 2
    model.flushPendingSaves()
    #expect(await model.webDAVSync.syncNow(trigger: .manual))
    #expect(model.sessions == [remoteSession])
    #expect(model.dayStartHour == 2)

    // Corrupt local data store refuses to sync
    let corruptFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: corruptFolder) }
    try FileManager.default.createDirectory(at: corruptFolder, withIntermediateDirectories: true)
    let corruptFile = corruptFolder.appendingPathComponent("data.json")
    try Data(#"{"sessions":["bad"]}"#.utf8).write(to: corruptFile)
    let corruptModel = AppModel(
        store: JSONAppDataStore(fileURL: corruptFile),
        systemEffectsEnabled: false,
        webDAVClient: WebDAVClient(transport: server),
        settingsStore: InMemoryAppSettingsStore()
    )
    #expect(corruptModel.webDAVSync.saveConfiguration(makeEnabledWebDAVConfig()))
    #expect(!(await corruptModel.webDAVSync.syncNow(trigger: .manual)))
    if case .failed = corruptModel.webDAVSync.status {
        // expected
    } else {
        Issue.record("Expected failed sync status when local store failed to load")
    }
}

@Test @MainActor func jianguoyunStyleSyncSkipsGETWhenRemoteRevisionUnchanged() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let server = InMemoryWebDAVServerTransport()
    server.omitPutETagHeader = true

    let model = AppModel(
        store: JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json")),
        systemEffectsEnabled: false,
        webDAVClient: WebDAVClient(transport: server),
        settingsStore: InMemoryAppSettingsStore()
    )
    #expect(model.webDAVSync.saveConfiguration(makeEnabledWebDAVConfig()))

    model.addArea(name: "Reading", colorHex: "#0A84FF")
    model.flushPendingSaves()
    #expect(await model.webDAVSync.syncNow(trigger: .manual))
    #expect(server.getCount == 0)

    // Subsequent syncs without remote changes skip GET (0 downstream snapshot bytes)
    model.dayStartHour = 5
    model.flushPendingSaves()
    #expect(await model.webDAVSync.syncNow(trigger: .manual))
    #expect(server.getCount == 0)

    #expect(await model.webDAVSync.syncNow(trigger: .manual))
    #expect(server.getCount == 0)
}
