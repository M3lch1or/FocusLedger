import Foundation
import Testing
@testable import FocusLedgerCore

@Test func colorGroupsMigrateAndPersistIncludingAnEmptyCollection() throws {
    let legacy = try JSONDecoder().decode(AppData.self, from: Data("{}".utf8))
    #expect(legacy.colorGroups == ColorGroupCard.defaults)
    let card = ColorGroupCard(name: "自定义暖色", primaryHex: "#EAB308", supportingHexes: ["#F97316", "#EF4444"])
    let data = AppData(colorGroups: [card])
    #expect(try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(data)) == data)
    let empty = AppData(colorGroups: [])
    #expect(try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(empty)).colorGroups.isEmpty)
}

@Test func colorGroupValidationNormalizesHexAndRejectsInvalidDrafts() {
    #expect(ColorHex.normalized(" f90 ") == "#FF9900")
    #expect(ColorHex.normalized("#a1b2c3") == "#A1B2C3")
    for value in ["#GG0000", "red", "#12345", "", "#12345678", "#１２３"] {
        #expect(ColorHex.normalized(value) == nil)
    }
    let valid = ColorGroupCard(name: " 暖色 ", primaryHex: "f90", supportingHexes: ["#F00"])
    #expect(valid.normalized?.id == valid.id)
    #expect(valid.normalized?.name == "暖色")
    #expect(valid.normalized?.primaryHex == "#FF9900")
    #expect(valid.normalized?.supportingHexes == ["#FF0000"])
    #expect(ColorGroupCard(name: "", primaryHex: "#FFFFFF", supportingHexes: ["#000000"]).normalized == nil)
    #expect(ColorGroupCard(name: "test", primaryHex: "#FFFFFF", supportingHexes: []).normalized == nil)
    #expect(ColorGroupCard(name: "test", primaryHex: "#FFFFFF", supportingHexes: ["wrong"]).normalized == nil)
}

@Test func generatedSupportingColorsAreDistinctStableAndWorkForNeutralSources() {
    for hex in ["#EAB308", "#2563EB", "#FFFFFF", "#000000", "#808080"] {
        for style in ColorHarmonyStyle.allCases {
            let colors = ColorGroupCard.suggestedSupportingColors(primaryHex: hex, style: style)
            #expect(colors.count == 5)
            #expect(Set(colors).count == colors.count)
            #expect(!colors.contains(hex))
            #expect(colors.allSatisfy { ColorHex.normalized($0) == $0 })
            #expect(colors == ColorGroupCard.suggestedSupportingColors(primaryHex: hex, style: style))
        }
    }
    #expect(ColorGroupCard.suggestedSupportingColors(primaryHex: "invalid", style: .warm).isEmpty)
}
