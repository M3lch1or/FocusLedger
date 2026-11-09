import FocusLedgerCore
import Foundation
import Testing
@testable import FocusLedger

private struct UnwritableStore: AppDataStoring {
    func load() throws -> AppData { AppData() }
    func save(_ data: AppData) throws { throw CocoaError(.fileWriteNoPermission) }
}

@Test @MainActor func finalSaveFailureIsReportedToQuitCaller() {
    let model = AppModel(store: UnwritableStore(), systemEffectsEnabled: false)
    model.focusMinutes = 25
    #expect(!model.flushPendingSaves())
    #expect(model.errorMessage != nil)
    #expect(!model.flushPendingSaves())
}

@Test @MainActor func loadFailureBlocksWritesToOriginalFile() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("data.json")
    let original = Data(#"{"sessions":["damaged-record"]}"#.utf8)
    try original.write(to: file)
    let model = AppModel(store: JSONAppDataStore(fileURL: file), systemEffectsEnabled: false)
    #expect(model.errorMessage != nil)
    model.errorMessage = nil
    model.focusMinutes = 25
    model.addArea(name: "新领域", colorHex: "#000000")
    #expect(model.errorMessage != nil)
    #expect(model.flushPendingSaves())
    #expect(try Data(contentsOf: file) == original)
}

@Test @MainActor func missingFileStillAllowsFirstSave() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = JSONAppDataStore(fileURL: folder.appendingPathComponent("data.json"))
    let model = AppModel(store: store, systemEffectsEnabled: false)
    #expect(model.errorMessage == nil)
    model.focusMinutes = 25
    #expect(model.flushPendingSaves())
    #expect(try store.load().focusMinutes == 25)
}
