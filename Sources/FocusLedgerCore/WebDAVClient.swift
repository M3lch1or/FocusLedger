import Foundation

public protocol WebDAVHTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public final class URLSessionWebDAVTransport: WebDAVHTTPTransport, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.timeoutIntervalForRequest = 20
            configuration.timeoutIntervalForResource = 60
            self.session = URLSession(configuration: configuration)
        }
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw WebDAVError.networkError(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw WebDAVError.invalidResponse
        }
        return (data, http)
    }
}

public enum WebDAVError: LocalizedError, Equatable, Sendable {
    case invalidConfiguration(String)
    case unauthorized
    case forbidden(String?)
    case rateLimited(String?)
    case insufficientStorage
    case preconditionFailed
    case conflictRetryExhausted
    case httpError(statusCode: Int, detail: String?)
    case invalidResponse
    case decodingFailed(String)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let reason):
            return "WebDAV 配置无效：\(reason)"
        case .unauthorized:
            return "WebDAV 认证失败，请检查用户名或密码。"
        case .forbidden(let detail):
            if let detail, !detail.isEmpty {
                return "WebDAV 拒绝访问（HTTP 403）：\(detail)"
            }
            return "WebDAV 拒绝访问（HTTP 403），请检查目录写入或读取权限。"
        case .rateLimited(let detail):
            if let detail, !detail.isEmpty {
                return "WebDAV 流量或请求频率受限：\(detail)"
            }
            return "WebDAV 流量或请求频率受限，请稍后再试。"
        case .insufficientStorage:
            return "WebDAV 远程存储空间不足（HTTP 507）。"
        case .preconditionFailed:
            return "远端数据已被其他设备更新，需要重新合并。"
        case .conflictRetryExhausted:
            return "远端数据并发更新冲突次数过多，请稍后重试。"
        case .httpError(let statusCode, let detail):
            if let detail, !detail.isEmpty {
                return "WebDAV 请求失败（HTTP \(statusCode)）：\(detail)"
            }
            return "WebDAV 请求失败（HTTP \(statusCode)）。"
        case .invalidResponse:
            return "WebDAV 服务器返回了无效的 HTTP 响应。"
        case .decodingFailed(let detail):
            return "远端同步数据格式无法解析：\(detail)"
        case .networkError(let detail):
            return "WebDAV 网络连接失败：\(detail)"
        }
    }
}

public struct RemoteSnapshotResult: Equatable, Sendable {
    public let envelope: SyncEnvelope
    public let eTag: String?

    public init(envelope: SyncEnvelope, eTag: String?) {
        self.envelope = envelope
        self.eTag = eTag
    }
}

public enum RemoteMetadataResult: Equatable, Sendable {
    case notFound
    case exists(revision: String, httpETag: String?)
    case unsupported
}

public final class WebDAVClient: Sendable {
    public static let snapshotFileName = "sync-snapshot.json"
    private let transport: any WebDAVHTTPTransport

    public init(transport: any WebDAVHTTPTransport = URLSessionWebDAVTransport()) {
        self.transport = transport
    }

    // MARK: - Public Operations

    public func testConnection(config: WebDAVConfiguration) async throws {
        let clean = try validatedConfig(config)
        let targetDir = try directoryURL(for: clean)

        let propfind = makeRequest(
            url: targetDir,
            method: "PROPFIND",
            config: clean,
            headers: ["Depth": "0"]
        )
        let (data, response) = try await transport.send(propfind)

        switch response.statusCode {
        case 200...299:
            return
        case 401:
            throw WebDAVError.unauthorized
        case 403, 429, 507:
            throw mapServerError(statusCode: response.statusCode, body: data)
        case 404, 409:
            try await ensureDirectory(config: clean)
        case 405, 501:
            // Fallback for minimal WebDAV servers that do not enable PROPFIND.
            let rootURL = try baseURL(for: clean)
            let options = makeRequest(url: rootURL, method: "OPTIONS", config: clean)
            let (optData, optionsResponse) = try await transport.send(options)
            guard (200...299).contains(optionsResponse.statusCode) else {
                throw mapServerError(statusCode: optionsResponse.statusCode, body: optData)
            }
        default:
            throw mapServerError(statusCode: response.statusCode, body: data)
        }
    }

    public func fetchRemoteMetadata(config: WebDAVConfiguration) async throws -> RemoteMetadataResult {
        let clean = try validatedConfig(config)
        let fileURL = try snapshotURL(for: clean)
        let request = makeRequest(
            url: fileURL,
            method: "PROPFIND",
            config: clean,
            headers: ["Depth": "0"]
        )
        let (data, response) = try await transport.send(request)

        switch response.statusCode {
        case 200...299:
            let httpETag = normalizedETag(from: response)
            let parsed = PropfindXMLParser.parse(data: data)
            if let revision = parsed.eTag ?? parsed.lastModified ?? httpETag {
                return .exists(revision: revision, httpETag: httpETag)
            }
            return .unsupported
        case 404:
            return .notFound
        case 405, 501:
            return .unsupported
        default:
            throw mapServerError(statusCode: response.statusCode, body: data)
        }
    }

    public func fetchSnapshot(config: WebDAVConfiguration) async throws -> RemoteSnapshotResult? {
        let clean = try validatedConfig(config)
        let fileURL = try snapshotURL(for: clean)
        let request = makeRequest(url: fileURL, method: "GET", config: clean)
        let (data, response) = try await transport.send(request)

        switch response.statusCode {
        case 200...299:
            do {
                let envelope = try SyncJSONCoding.decodeWireEnvelope(from: data)
                return RemoteSnapshotResult(envelope: envelope, eTag: normalizedETag(from: response))
            } catch {
                throw WebDAVError.decodingFailed(error.localizedDescription)
            }
        case 404:
            return nil
        default:
            throw mapServerError(statusCode: response.statusCode, body: data)
        }
    }

    public func uploadSnapshot(
        _ envelope: SyncEnvelope,
        expectedETag: String?,
        remoteExisted: Bool,
        config: WebDAVConfiguration
    ) async throws -> String? {
        let clean = try validatedConfig(config)
        let fileURL = try snapshotURL(for: clean)
        let body = try SyncJSONCoding.encodeWireEnvelope(envelope)

        if !remoteExisted {
            try await ensureDirectory(config: clean)
        }

        let conditionalHeaders = makeConditionalHeaders(
            expectedETag: expectedETag,
            remoteExisted: remoteExisted
        )
        var request = makeRequest(
            url: fileURL,
            method: "PUT",
            config: clean,
            headers: ["Content-Type": "application/json; charset=utf-8"].merging(conditionalHeaders) { _, new in new },
            body: body
        )
        var (data, response) = try await transport.send(request)

        if response.statusCode == 404 || response.statusCode == 409 {
            try await ensureDirectory(config: clean)
            (data, response) = try await transport.send(request)
        }

        if (response.statusCode == 400 || response.statusCode == 501), !conditionalHeaders.isEmpty {
            // Some minimal WebDAV servers reject If-Match / If-None-Match headers on PUT.
            request = makeRequest(
                url: fileURL,
                method: "PUT",
                config: clean,
                headers: ["Content-Type": "application/json; charset=utf-8"],
                body: body
            )
            (data, response) = try await transport.send(request)
        }

        switch response.statusCode {
        case 200...299:
            return normalizedETag(from: response)
        case 412:
            throw WebDAVError.preconditionFailed
        default:
            throw mapServerError(statusCode: response.statusCode, body: data)
        }
    }

    // MARK: - Directory & Request Helpers

    public func ensureDirectory(config: WebDAVConfiguration) async throws {
        let clean = try validatedConfig(config)
        var current = try baseURL(for: clean)
        let segments = clean.remoteDirectory.split(separator: "/").map(String.init)
        for segment in segments where !segment.isEmpty {
            current.appendPathComponent(segment, isDirectory: true)
            let mkcol = makeRequest(url: current, method: "MKCOL", config: clean)
            let (data, response) = try await transport.send(mkcol)
            switch response.statusCode {
            case 200...299, 301, 405:
                // 201 Created, or 301/405 when the collection already exists.
                continue
            default:
                throw mapServerError(
                    statusCode: response.statusCode,
                    body: data,
                    fallbackDetail: "无法创建远程目录 \(segment)"
                )
            }
        }
    }

    private func validatedConfig(_ config: WebDAVConfiguration) throws -> WebDAVConfiguration {
        let clean = config.trimmed
        guard clean.hasValidEndpoint else {
            throw WebDAVError.invalidConfiguration("请输入有效的 http:// 或 https:// 服务器地址和远程目录。")
        }
        guard !clean.username.isEmpty, !clean.password.isEmpty else {
            throw WebDAVError.invalidConfiguration("请填写 WebDAV 用户名和密码。")
        }
        return clean
    }

    private func baseURL(for config: WebDAVConfiguration) throws -> URL {
        guard let url = URL(string: config.serverURL) else {
            throw WebDAVError.invalidConfiguration("服务器地址格式无效。")
        }
        return url
    }

    private func directoryURL(for config: WebDAVConfiguration) throws -> URL {
        var url = try baseURL(for: config)
        for segment in config.remoteDirectory.split(separator: "/").map(String.init) where !segment.isEmpty {
            url.appendPathComponent(segment, isDirectory: true)
        }
        return url
    }

    private func snapshotURL(for config: WebDAVConfiguration) throws -> URL {
        try directoryURL(for: config).appendingPathComponent(Self.snapshotFileName, isDirectory: false)
    }

    private func makeConditionalHeaders(expectedETag: String?, remoteExisted: Bool) -> [String: String] {
        if remoteExisted {
            if let expectedETag, !expectedETag.isEmpty {
                return ["If-Match": expectedETag]
            }
            return [:]
        }
        return ["If-None-Match": "*"]
    }

    private func makeRequest(
        url: URL,
        method: String,
        config: WebDAVConfiguration,
        headers: [String: String] = [:],
        body: Data? = nil
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let credentials = "\(config.username):\(config.password)"
        if let credentialData = credentials.data(using: .utf8) {
            request.setValue("Basic \(credentialData.base64EncodedString())", forHTTPHeaderField: "Authorization")
        }
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.httpBody = body
        return request
    }

    private func normalizedETag(from response: HTTPURLResponse) -> String? {
        guard let raw = response.value(forHTTPHeaderField: "ETag")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private func mapServerError(
        statusCode: Int,
        body: Data,
        fallbackDetail: String? = nil
    ) -> WebDAVError {
        let parsed = ErrorXMLParser.parse(data: body)
        let detail = [parsed.exception, parsed.message]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ": ")
        let effectiveDetail = detail.isEmpty ? fallbackDetail : detail

        switch statusCode {
        case 401:
            return .unauthorized
        case 403:
            if parsed.exception?.localizedCaseInsensitiveContains("TrafficRate") == true
                || parsed.exception?.localizedCaseInsensitiveContains("RateLimit") == true
                || parsed.message?.localizedCaseInsensitiveContains("traffic rate") == true {
                return .rateLimited(
                    "坚果云 WebDAV 下行流量配额暂不足（\(effectiveDetail ?? "TrafficRateExhausted")），请稍后待流量恢复后再同步。"
                )
            }
            return .forbidden(effectiveDetail)
        case 429:
            return .rateLimited(effectiveDetail)
        case 507:
            return .insufficientStorage
        default:
            return .httpError(statusCode: statusCode, detail: effectiveDetail)
        }
    }
}

// MARK: - Lightweight WebDAV XML Parsers

private final class PropfindXMLParser: NSObject, XMLParserDelegate {
    private var currentElement = ""
    private var currentText = ""
    private var eTag: String?
    private var lastModified: String?

    static func parse(data: Data) -> (eTag: String?, lastModified: String?) {
        let delegate = PropfindXMLParser()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = delegate
        parser.parse()
        return (delegate.eTag, delegate.lastModified)
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName.lowercased()
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName.lowercased() {
        case "getetag" where !trimmed.isEmpty && eTag == nil:
            eTag = trimmed
        case "getlastmodified" where !trimmed.isEmpty && lastModified == nil:
            lastModified = trimmed
        default:
            break
        }
        currentElement = ""
        currentText = ""
    }
}

private final class ErrorXMLParser: NSObject, XMLParserDelegate {
    private var currentText = ""
    private var exception: String?
    private var message: String?

    static func parse(data: Data) -> (exception: String?, message: String?) {
        guard !data.isEmpty else { return (nil, nil) }
        let delegate = ErrorXMLParser()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = delegate
        parser.parse()
        return (delegate.exception, delegate.message)
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName.lowercased() {
        case "exception" where !trimmed.isEmpty && exception == nil:
            exception = trimmed
        case "message" where !trimmed.isEmpty && message == nil:
            message = trimmed
        default:
            break
        }
        currentText = ""
    }
}
