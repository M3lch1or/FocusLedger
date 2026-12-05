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
            return "WebDAV 认证失败，请检查用户名、密码或目录访问权限。"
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
            return "远端同步文件格式无法解析：\(detail)"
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
        let (_, response) = try await transport.send(propfind)

        switch response.statusCode {
        case 200...299:
            return
        case 401, 403:
            throw WebDAVError.unauthorized
        case 404, 409:
            try await ensureDirectory(config: clean)
        case 405, 501:
            // Fallback for minimal WebDAV servers that do not enable PROPFIND.
            let rootURL = try baseURL(for: clean)
            let options = makeRequest(url: rootURL, method: "OPTIONS", config: clean)
            let (_, optionsResponse) = try await transport.send(options)
            if optionsResponse.statusCode == 401 || optionsResponse.statusCode == 403 {
                throw WebDAVError.unauthorized
            }
            guard (200...299).contains(optionsResponse.statusCode) else {
                throw WebDAVError.httpError(statusCode: optionsResponse.statusCode, detail: nil)
            }
        default:
            throw WebDAVError.httpError(statusCode: response.statusCode, detail: nil)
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
                let envelope = try SyncJSONCoding.decoder.decode(SyncEnvelope.self, from: data)
                return RemoteSnapshotResult(envelope: envelope, eTag: normalizedETag(from: response))
            } catch {
                throw WebDAVError.decodingFailed(error.localizedDescription)
            }
        case 404:
            return nil
        case 401, 403:
            throw WebDAVError.unauthorized
        default:
            throw WebDAVError.httpError(statusCode: response.statusCode, detail: nil)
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
        let body = try SyncJSONCoding.encoder.encode(envelope)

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
        var (_, response) = try await transport.send(request)

        if response.statusCode == 404 || response.statusCode == 409 {
            try await ensureDirectory(config: clean)
            (_, response) = try await transport.send(request)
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
            (_, response) = try await transport.send(request)
        }

        switch response.statusCode {
        case 200...299:
            return normalizedETag(from: response)
        case 401, 403:
            throw WebDAVError.unauthorized
        case 412:
            throw WebDAVError.preconditionFailed
        default:
            throw WebDAVError.httpError(statusCode: response.statusCode, detail: nil)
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
            let (_, response) = try await transport.send(mkcol)
            switch response.statusCode {
            case 200...299, 301, 405:
                // 201 Created, or 301/405 when the collection already exists.
                continue
            case 401, 403:
                throw WebDAVError.unauthorized
            default:
                throw WebDAVError.httpError(statusCode: response.statusCode, detail: "无法创建远程目录 \(segment)")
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
}
