import Combine
import FocusLedgerCore
import Foundation
import Testing
@testable import FocusLedger

private struct EmptyStore: AppDataStoring {
    func load() throws -> AppData { AppData() }
    func save(_ data: AppData) throws {}
}

@Test @MainActor func navigationDoesNotInvalidateLedgerPages() {
    let model = AppModel(store: EmptyStore())
    var ledgerNotifications = 0
    var navigationNotifications = 0
    let ledger = model.objectWillChange.sink { ledgerNotifications += 1 }
    let navigation = model.navigation.objectWillChange.sink { navigationNotifications += 1 }
    for page in [AppModel.Page.statistics, .areas, .settings, .timer] {
        model.selectedPage = page
        #expect(model.navigation.selectedPage == page)
    }
    #expect(ledgerNotifications == 0)
    #expect(navigationNotifications == 4)
    withExtendedLifetime((ledger, navigation)) {}
}

@Test @MainActor func statisticsCacheSurvivesNavigationAndInvalidatesAfterEdits() {
    let model = AppModel(store: EmptyStore())
    var computations = 0
    func count() -> Int {
        model.cachedStatistics(for: "test.area.count") {
            computations += 1
            return model.areas.count
        }
    }
    #expect(count() == 0)
    model.selectedPage = .statistics
    #expect(count() == 0)
    #expect(computations == 1)
    model.addArea(name: "test", colorHex: "#000000")
    #expect(count() == 1)
    #expect(computations == 2)
    let area = model.areas[0]
    model.updateArea(area, name: area.name, colorHex: area.colorHex)
    #expect(count() == 1)
    #expect(computations == 2)
    model.flushPendingSaves()
}
