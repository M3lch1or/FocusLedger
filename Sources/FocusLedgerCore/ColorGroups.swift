import Foundation
import MaterialColorUtilities

public enum ColorHex {
    public static func normalized(_ value: String) -> String? {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard [3, 6].contains(text.count),
              text.unicodeScalars.allSatisfy({ (48...57).contains($0.value) || (65...70).contains($0.value) || (97...102).contains($0.value) }) else { return nil }
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        return "#" + text.uppercased()
    }
}

public enum ColorHarmonyStyle: String, CaseIterable, Identifiable, Sendable {
    case analogous, warm, cool
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .analogous: return "邻近色"
        case .warm: return "暖色调"
        case .cool: return "冷色调"
        }
    }
}

public struct ColorGroupCard: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var primaryHex: String
    public var supportingHexes: [String]

    public init(id: UUID = UUID(), name: String, primaryHex: String, supportingHexes: [String]) {
        self.id = id
        self.name = name
        self.primaryHex = primaryHex
        self.supportingHexes = supportingHexes
    }

    public var normalized: Self? {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let primary = ColorHex.normalized(primaryHex),
              !supportingHexes.isEmpty, supportingHexes.count <= 12 else { return nil }
        let supporting = supportingHexes.compactMap(ColorHex.normalized)
        guard supporting.count == supportingHexes.count else { return nil }
        return Self(id: id, name: title, primaryHex: primary, supportingHexes: supporting)
    }

    public static func suggestedSupportingColors(primaryHex: String, style: ColorHarmonyStyle) -> [String] {
        guard let hex = ColorHex.normalized(primaryHex), let rgb = Int(hex.dropFirst(), radix: 16) else { return [] }
        let argb = rgb | 0xFF000000
        let source = Hct(argb)
        let tones: [Double] = [72, 60, 52, 44, 78]
        let hues: [Double]
        switch style {
        case .analogous:
            let seed = FocusLedgerHarmony.color(hue: source.hue, chroma: max(38, min(70, source.chroma)), tone: 60)
            hues = FocusLedgerHarmony.analogous(argb: seed)
                .filter { $0 != seed }.prefix(5).map { Hct($0).hue }
        case .warm:
            let base = min(110, max(30, source.hue))
            hues = [base - 18, base - 36, base - 54, base - 72, base + 12].map { min(115, max(20, $0)) }
        case .cool:
            let base = min(275, max(175, source.hue))
            hues = [-40.0, -20, 20, 40, 60].map { min(300, max(155, base + $0)) }
        }
        // Tonal variation keeps even neutral source colors useful as a palette.
        var result: [String] = []
        for (index, hue) in hues.enumerated() {
            let value = FocusLedgerHarmony.color(hue: hue, chroma: max(38, min(70, source.chroma)), tone: tones[index])
            let candidate = String(format: "#%06X", value & 0xFFFFFF)
            if candidate != hex && !result.contains(candidate) { result.append(candidate) }
        }
        return result
    }

    public static let defaults: [Self] = [
        Self(id: UUID(uuidString: "B2444392-2DC7-4B8E-A4F2-000000000001")!, name: "暖阳", primaryHex: "#EAB308", supportingHexes: ["#F59E0B", "#F97316", "#EF4444", "#B45309", "#FBBF24"]),
        Self(id: UUID(uuidString: "B2444392-2DC7-4B8E-A4F2-000000000002")!, name: "海蓝", primaryHex: "#2563EB", supportingHexes: ["#06B6D4", "#38BDF8", "#6366F1", "#1D4ED8", "#0D9488"]),
        Self(id: UUID(uuidString: "B2444392-2DC7-4B8E-A4F2-000000000003")!, name: "森林", primaryHex: "#16A34A", supportingHexes: ["#65A30D", "#14B8A6", "#15803D", "#A3A635", "#059669"]),
        Self(id: UUID(uuidString: "B2444392-2DC7-4B8E-A4F2-000000000004")!, name: "紫藤", primaryHex: "#9333EA", supportingHexes: ["#C084FC", "#6366F1", "#D946EF", "#7C3AED", "#DB2777"]),
    ]
}
