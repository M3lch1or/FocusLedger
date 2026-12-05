import Foundation
import Testing
@testable import FocusLedgerCore

// MARK: - Mock WebDAV Server Transport

final class MockWebDAVTransport: WebDAVHTTPTransport, @unchecked Sendable {
    struct RecordedRequest: Sendable {
        let method: String
        let url: URL
        let headers: [String: String]
        let body: Data?
    }

    private let lock = NSLock()
    private(set) var requests: [RecordedRequest] = []
    private var collections: Set<String> = ["/dav/"]
    private var files: [String: (data: Data, eTag: String)] = [:]
    private var eTagCounter = 0

    var expectedAuthorization: String?
    var propfindFallbackStatus: Int?
    var rejectConditionalHeaders = false
    var injectPreconditionFailureOnce = false
    var omitPutETagHeader = false
    var injectTrafficRateExhaustedOnGET = false
    var simulatedRemoteHook: (@Sendable (inout [String: (data: Data, eTag: String)], inout Int) -> Void)?

    func seedSnapshot(_ envelope: SyncEnvelope, path: String = "/dav/FocusLedger/sync-snapshot.json") throws {
        let data = try SyncJSONCoding.encodeWireEnvelope(envelope)
        lock.withLock {
            collections.insert("/dav/FocusLedger/")
            eTagCounter += 1
            files[path] = (data, "\"etag-\(eTagCounter)\"")
        }
    }

    func currentSnapshot(path: String = "/dav/FocusLedger/sync-snapshot.json") throws -> SyncEnvelope? {
        let data = lock.withLock { files[path]?.data }
        guard let data else { return nil }
        return try SyncJSONCoding.decodeWireEnvelope(from: data)
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        let method = request.httpMethod ?? "GET"
        let headers = request.allHTTPHeaderFields ?? [:]
        let collectionPath = normalizedCollectionPath(url.path)

        return lock.withLock {
            requests.append(RecordedRequest(method: method, url: url, headers: headers, body: request.httpBody))

            if let expectedAuthorization, headers["Authorization"] != expectedAuthorization {
                return (Data(), makeResponse(url: url, status: 401))
            }

            switch method {
            case "PROPFIND":
                if let propfindFallbackStatus {
                    return (Data(), makeResponse(url: url, status: propfindFallbackStatus))
                }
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
                    return (Data(xml.utf8), makeResponse(url: url, status: 207))
                }
                if collections.contains(collectionPath) {
                    return (Data(), makeResponse(url: url, status: 207))
                }
                return (Data(), makeResponse(url: url, status: 404))

            case "OPTIONS":
                return (Data(), makeResponse(url: url, status: 200))

            case "MKCOL":
                collections.insert(collectionPath)
                return (Data(), makeResponse(url: url, status: 201))

            case "GET":
                if injectTrafficRateExhaustedOnGET {
                    let xml = """
                    <?xml version="1.0" encoding="UTF-8"?>
                    <d:error xmlns:d="DAV:" xmlns:s="http://ns.jianguoyun.com">
                      <s:exception>TrafficRateExhausted</s:exception>
                      <s:message>The downstream traffic rate is exhausted.</s:message>
                    </d:error>
                    """
                    return (Data(xml.utf8), makeResponse(url: url, status: 403))
                }
                guard let entry = files[url.path] else {
                    return (Data(), makeResponse(url: url, status: 404))
                }
                return (entry.data, makeResponse(url: url, status: 200, headers: ["ETag": entry.eTag]))

            case "PUT":
                if rejectConditionalHeaders, headers["If-Match"] != nil || headers["If-None-Match"] != nil {
                    return (Data(), makeResponse(url: url, status: 501))
                }

                let normalizedParent = normalizedCollectionPath(url.deletingLastPathComponent().path)
                guard collections.contains(normalizedParent) else {
                    return (Data(), makeResponse(url: url, status: 409))
                }

                if injectPreconditionFailureOnce {
                    injectPreconditionFailureOnce = false
                    simulatedRemoteHook?(&files, &eTagCounter)
                    return (Data(), makeResponse(url: url, status: 412))
                }

                if let ifNoneMatch = headers["If-None-Match"], ifNoneMatch == "*", files[url.path] != nil {
                    return (Data(), makeResponse(url: url, status: 412))
                }

                if let ifMatch = headers["If-Match"] {
                    guard let existing = files[url.path], existing.eTag == ifMatch else {
                        return (Data(), makeResponse(url: url, status: 412))
                    }
                }

                eTagCounter += 1
                let newETag = "\"etag-\(eTagCounter)\""
                files[url.path] = (request.httpBody ?? Data(), newETag)
                let responseHeaders = omitPutETagHeader ? [:] : ["ETag": newETag]
                return (Data(), makeResponse(url: url, status: 201, headers: responseHeaders))

            default:
                return (Data(), makeResponse(url: url, status: 405))
            }
        }
    }

    private func normalizedCollectionPath(_ path: String) -> String {
        path.hasSuffix("/") ? path : path + "/"
    }

    private func makeResponse(url: URL, status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }
}

// MARK: - Configuration & Storage Tests

@Test func webDAVConfigurationValidationAndFileStoragePermissions() throws {
    let validHTTP = WebDAVConfiguration(
        isEnabled: true,
        serverURL: " http://100.64.0.10:5005/ ",
        remoteDirectory: "/FocusLedger/sync/",
        username: " alice ",
        password: "secret"
    )
    #expect(validHTTP.isConfigured)
    #expect(validHTTP.trimmed.remoteDirectory == "FocusLedger/sync")
    #expect(validHTTP.trimmed.serverURL == "http://100.64.0.10:5005/")
    #expect(validHTTP.trimmed.username == "alice")

    let traversal = WebDAVConfiguration(
        serverURL: "https://dav.example.com/dav",
        remoteDirectory: "../escape",
        username: "alice",
        password: "secret"
    )
    #expect(!traversal.hasValidEndpoint)
    #expect(!traversal.isConfigured)

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let configFile = folder.appendingPathComponent("webdav-config.json")
    let configStore = JSONWebDAVConfigStore(fileURL: configFile)
    try configStore.save(validHTTP.trimmed)
    #expect(try configStore.load() == validHTTP.trimmed)

    let attrs = try FileManager.default.attributesOfItem(atPath: configFile.path)
    let posix = attrs[.posixPermissions] as? Int
    #expect(posix == 0o600)

    let stateStore = JSONSyncStateStore(fileURL: folder.appendingPathComponent("webdav-sync-state.json"))
    let state = SyncLocalState(lastSyncedAt: Date(timeIntervalSince1970: 1_796_000_000), lastRemoteETag: "\"v1\"")
    try stateStore.save(state)
    #expect(try stateStore.load() == state)
}

// MARK: - Bidirectional Merge Tests

@Test func mergePreservesIndependentAdditionsAcrossTwoDevices() {
    let t0 = Date(timeIntervalSince1970: 1_796_000_000)
    let t1 = t0.addingTimeInterval(60)
    let t2 = t0.addingTimeInterval(120)

    let areaID = UUID()
    let projA = FocusProject(name: "Project A", createdAt: t1)
    let projB = FocusProject(name: "Project B", createdAt: t2)

    let localArea = FocusArea(id: areaID, name: "Work", colorHex: "#0A84FF", createdAt: t0, projects: [projA])
    let remoteArea = FocusArea(id: areaID, name: "Work", colorHex: "#0A84FF", createdAt: t0, projects: [projB])

    let sessionA = FocusSession(
        areaID: areaID, areaName: "Work", areaColorHex: "#0A84FF",
        projectID: projA.id, projectName: projA.name, projectColorHex: projA.colorHex,
        startedAt: t1, endedAt: t1.addingTimeInterval(300),
        focusedSeconds: 300, plannedSeconds: 300, completed: true
    )
    let sessionB = FocusSession(
        areaID: areaID, areaName: "Work", areaColorHex: "#0A84FF",
        projectID: projB.id, projectName: projB.name, projectColorHex: projB.colorHex,
        startedAt: t2, endedAt: t2.addingTimeInterval(600),
        focusedSeconds: 600, plannedSeconds: 600, completed: true
    )

    var localState = SyncLocalState()
    let localPayload = SyncDataPayload(areas: [localArea], sessions: [sessionA])
    SyncMergeEngine.reconcileLocalChanges(currentPayload: localPayload, into: &localState, now: t1)

    var remoteState = SyncLocalState()
    let remotePayload = SyncDataPayload(areas: [remoteArea], sessions: [sessionB])
    SyncMergeEngine.reconcileLocalChanges(currentPayload: remotePayload, into: &remoteState, now: t2)
    let remoteEnvelope = SyncEnvelope(
        updatedAt: t2,
        updatedByDeviceID: remoteState.deviceID,
        payload: remotePayload,
        metadata: remoteState.metadata
    )

    let merged = SyncMergeEngine.merge(
        localPayload: localPayload,
        localMetadata: localState.metadata,
        remoteEnvelope: remoteEnvelope,
        now: t2
    )

    #expect(merged.shouldApplyToLocal)
    #expect(merged.shouldUploadRemote)
    #expect(merged.mergedPayload.areas.count == 1)
    #expect(merged.mergedPayload.areas[0].projects.map(\.id) == [projA.id, projB.id])
    #expect(merged.mergedPayload.sessions.map(\.id) == [sessionA.id, sessionB.id])
}

@Test func mergeRespectsTombstonesAndNewerEditsBeatOlderDeletions() {
    let t0 = Date(timeIntervalSince1970: 1_796_000_000)
    let tDelete = t0.addingTimeInterval(1000)
    let tEditLater = t0.addingTimeInterval(1200)

    let area = FocusArea(name: "Study", colorHex: "#0A84FF", createdAt: t0)
    let sessionDeleted = FocusSession(
        areaID: area.id, areaName: area.name, areaColorHex: area.colorHex,
        startedAt: t0, endedAt: t0.addingTimeInterval(300),
        focusedSeconds: 300, plannedSeconds: 300, completed: true
    )
    var sessionResurrectedByNewerEdit = FocusSession(
        areaID: area.id, areaName: area.name, areaColorHex: area.colorHex,
        startedAt: t0.addingTimeInterval(400), endedAt: t0.addingTimeInterval(700),
        focusedSeconds: 300, plannedSeconds: 300, completed: true
    )

    let basePayload = SyncDataPayload(
        areas: [area],
        sessions: [sessionDeleted, sessionResurrectedByNewerEdit]
    )

    // Device A deletes both sessions at tDelete
    var stateA = SyncLocalState()
    SyncMergeEngine.reconcileLocalChanges(currentPayload: basePayload, into: &stateA, now: t0)
    let payloadAfterDeleteA = SyncDataPayload(areas: [area], sessions: [])
    SyncMergeEngine.reconcileLocalChanges(currentPayload: payloadAfterDeleteA, into: &stateA, now: tDelete)
    let envelopeA = SyncEnvelope(
        updatedAt: tDelete,
        updatedByDeviceID: stateA.deviceID,
        payload: payloadAfterDeleteA,
        metadata: stateA.metadata
    )

    // Device B keeps sessionDeleted untouched, but edits sessionResurrectedByNewerEdit at tEditLater > tDelete
    var stateB = SyncLocalState()
    SyncMergeEngine.reconcileLocalChanges(currentPayload: basePayload, into: &stateB, now: t0)
    sessionResurrectedByNewerEdit.areaName = "Updated Study"
    let payloadEditedB = SyncDataPayload(
        areas: [area],
        sessions: [sessionDeleted, sessionResurrectedByNewerEdit]
    )
    SyncMergeEngine.reconcileLocalChanges(currentPayload: payloadEditedB, into: &stateB, now: tEditLater)

    let merged = SyncMergeEngine.merge(
        localPayload: payloadEditedB,
        localMetadata: stateB.metadata,
        remoteEnvelope: envelopeA,
        now: tEditLater
    )

    #expect(merged.mergedPayload.sessions == [sessionResurrectedByNewerEdit])
    #expect(merged.mergedMetadata.deletedSessions[sessionDeleted.id] == tDelete)
    #expect(merged.mergedMetadata.deletedSessions[sessionResurrectedByNewerEdit.id] == nil)
}

@Test func brandNewDeviceInheritsRemoteSettingsAndDeletedDefaultColorCards() {
    let t0 = Date(timeIntervalSince1970: 1_796_000_000)
    let t1 = t0.addingTimeInterval(30)

    // Device A deletes the first default color card and customizes settings
    var stateA = SyncLocalState()
    let initialA = SyncDataPayload()
    SyncMergeEngine.reconcileLocalChanges(currentPayload: initialA, into: &stateA, now: t0)

    let remainingCards = Array(ColorGroupCard.defaults.dropFirst())
    let customSettings = SyncSettingsSnapshot(
        focusMinutes: 45,
        restMinutes: 15,
        dayStartHour: 6,
        themeRawValue: "dark",
        areasChartGranularity: .detailed,
        statisticsChartGranularity: .detailed
    )
    let payloadA = SyncDataPayload(colorGroups: remainingCards, settings: customSettings)
    SyncMergeEngine.reconcileLocalChanges(currentPayload: payloadA, into: &stateA, now: t1)
    let envelopeA = SyncEnvelope(
        updatedAt: t1,
        updatedByDeviceID: stateA.deviceID,
        payload: payloadA,
        metadata: stateA.metadata
    )

    // Device B is brand new with untouched defaults
    var stateB = SyncLocalState()
    let freshPayloadB = SyncDataPayload()
    SyncMergeEngine.reconcileLocalChanges(currentPayload: freshPayloadB, into: &stateB, now: t1.addingTimeInterval(10))

    let merged = SyncMergeEngine.merge(
        localPayload: freshPayloadB,
        localMetadata: stateB.metadata,
        remoteEnvelope: envelopeA,
        now: t1.addingTimeInterval(10)
    )

    #expect(merged.shouldApplyToLocal)
    #expect(merged.mergedPayload.colorGroups == remainingCards)
    #expect(merged.mergedPayload.settings == customSettings)
}

// MARK: - WebDAV Client Protocol Tests

@Test func webDAVClientHandlesDirectoryCreationConflictsAndAuthErrors() async throws {
    let transport = MockWebDAVTransport()
    let authHeader = "Basic " + Data("alice:secret".utf8).base64EncodedString()
    transport.expectedAuthorization = authHeader

    let client = WebDAVClient(transport: transport)
    let config = WebDAVConfiguration(
        isEnabled: true,
        serverURL: "https://dav.example.com/dav",
        remoteDirectory: "FocusLedger",
        username: "alice",
        password: "secret"
    )

    // testConnection creates missing collection via MKCOL after 404 PROPFIND
    try await client.testConnection(config: config)
    #expect(transport.requests.map(\.method) == ["PROPFIND", "MKCOL"])

    // Initial fetch returns nil on 404
    let initialRemote = try await client.fetchSnapshot(config: config)
    #expect(initialRemote == nil)

    // Upload sends If-None-Match: * and returns ETag
    let now = Date(timeIntervalSince1970: 1_796_000_000)
    let envelope = SyncEnvelope(
        updatedAt: now,
        updatedByDeviceID: UUID(),
        payload: SyncDataPayload(),
        metadata: SyncMetadata()
    )
    let eTag1 = try await client.uploadSnapshot(envelope, expectedETag: nil, remoteExisted: false, config: config)
    #expect(eTag1 != nil)

    // Subsequent upload with stale ETag throws preconditionFailed
    await #expect(throws: WebDAVError.preconditionFailed) {
        _ = try await client.uploadSnapshot(envelope, expectedETag: "\"wrong\"", remoteExisted: true, config: config)
    }

    // Subsequent upload with matching ETag succeeds
    let eTag2 = try await client.uploadSnapshot(envelope, expectedETag: eTag1, remoteExisted: true, config: config)
    #expect(eTag2 != nil && eTag2 != eTag1)

    // Bad password raises unauthorized
    var badConfig = config
    badConfig.password = "wrong"
    await #expect(throws: WebDAVError.unauthorized) {
        try await client.testConnection(config: badConfig)
    }

    // Minimal server rejecting conditional headers still succeeds via fallback
    transport.rejectConditionalHeaders = true
    let eTag3 = try await client.uploadSnapshot(envelope, expectedETag: eTag2, remoteExisted: true, config: config)
    #expect(eTag3 != nil)

    // Nested directory creation issues MKCOL sequentially per segment
    var nestedConfig = config
    nestedConfig.remoteDirectory = "FocusLedger/nested/v1"
    try await client.ensureDirectory(config: nestedConfig)
    #expect(transport.requests.suffix(3).map { $0.url.path } == [
        "/dav/FocusLedger",
        "/dav/FocusLedger/nested",
        "/dav/FocusLedger/nested/v1",
    ])

    // PROPFIND returning 405 falls back to OPTIONS
    transport.propfindFallbackStatus = 405
    try await client.testConnection(config: config)
    #expect(transport.requests.last?.method == "OPTIONS")

    // 403 TrafficRateExhausted maps to rateLimited instead of unauthorized
    transport.propfindFallbackStatus = nil
    transport.injectTrafficRateExhaustedOnGET = true
    do {
        _ = try await client.fetchSnapshot(config: config)
        Issue.record("Expected rateLimited error")
    } catch let error as WebDAVError {
        if case .rateLimited(let detail) = error {
            #expect(detail?.contains("TrafficRateExhausted") == true)
        } else {
            Issue.record("Expected .rateLimited, got \(error)")
        }
    }
}

@Test func wireEnvelopeCompressesAndSupportsLegacyPlainJSON() throws {
    let area = FocusArea(name: "Test", colorHex: "#0A84FF")
    let now = Date(timeIntervalSince1970: 1_796_000_000)
    let sessions = (0..<200).map { i in
        FocusSession(
            areaID: area.id, areaName: area.name, areaColorHex: area.colorHex,
            startedAt: now.addingTimeInterval(Double(i) * 3600),
            endedAt: now.addingTimeInterval(Double(i) * 3600 + 1500),
            focusedSeconds: 1500, plannedSeconds: 1500, completed: true
        )
    }
    let envelope = SyncEnvelope(
        updatedAt: now,
        updatedByDeviceID: UUID(),
        payload: SyncDataPayload(areas: [area], sessions: sessions),
        metadata: SyncMetadata()
    )

    let plainData = try SyncJSONCoding.encoder.encode(envelope)
    let wireData = try SyncJSONCoding.encodeWireEnvelope(envelope)
    #expect(wireData.count < plainData.count / 2)
    #expect(try SyncJSONCoding.decodeWireEnvelope(from: wireData) == envelope)
    #expect(try SyncJSONCoding.decodeWireEnvelope(from: plainData) == envelope)
}
