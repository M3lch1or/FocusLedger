import SwiftUI

extension Color {
    /// Palette sampled from the app icon: the ring gradient and its navy backing.
    static let brand = Color(hex: "#0C67EA")
    static let brandBright = Color(hex: "#1DBCFD")
    static let brandDeep = Color(hex: "#0E2C53")

    init(hex: String) {
        let value = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    #if canImport(AppKit)
    var hexString: String {
        guard let srgb = NSColor(self).usingColorSpace(.sRGB) else {
            return "#0A84FF"
        }
        let r = Int(round(max(0, min(1, srgb.redComponent)) * 255))
        let g = Int(round(max(0, min(1, srgb.greenComponent)) * 255))
        let b = Int(round(max(0, min(1, srgb.blueComponent)) * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
    #endif
}
