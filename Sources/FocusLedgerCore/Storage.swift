import Foundation

public protocol AppDataStoring: Sendable {
    func load() throws -> AppData
    func save(_ data: AppData) throws
}

public struct JSONAppDataStore: AppDataStoring, Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let baseURL = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first!
            self.fileURL = baseURL
                .appendingPathComponent("FocusLedger", isDirectory: true)
                .appendingPathComponent("focus-data.json")
        }
    }

    public func load() throws -> AppData {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return AppData()
        }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder.focusLedger.decode(AppData.self, from: data)
    }

    public func save(_ value: AppData) throws {
        let folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: folder,
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder.focusLedger.encode(value)
        try data.write(to: fileURL, options: [.atomic])
    }
}

private extension JSONEncoder {
    static var focusLedger: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }
}

private extension JSONDecoder {
    static var focusLedger: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}
