import SwiftUI
import UIKit

/// The hues a category group can take (`FinanceColor.group`). Each swatch has
/// a bright shade for a dark background and a deeper one for light mode, so
/// it keeps its contrast on white. Order matters: consecutive groups take
/// consecutive slots, and adjacent slots stay apart.
nonisolated enum Palette {
    struct Swatch: Identifiable, Sendable {
        let id: String
        let name: String
        let dark: UInt32
        let light: UInt32
    }

    static let swatches: [Swatch] = [
        Swatch(id: "#c8f23f", name: "Limon", dark: 0xC8F23F, light: 0x5F7D00),
        Swatch(id: "#5b9cff", name: "Mavi", dark: 0x5B9CFF, light: 0x1F5FCC),
        Swatch(id: "#f072c4", name: "Pembe", dark: 0xF072C4, light: 0xB82F88),
        Swatch(id: "#34d8c4", name: "Turkuaz", dark: 0x34D8C4, light: 0x00806F),
        Swatch(id: "#a78bfa", name: "Mor", dark: 0xA78BFA, light: 0x6A4BD6),
        Swatch(id: "#ffb451", name: "Kehribar", dark: 0xFFB451, light: 0xA86300),
    ]

    static func swatch(for hex: String) -> Swatch {
        if let match = swatches.first(where: { $0.id.caseInsensitiveCompare(hex) == .orderedSame }) {
            return match
        }
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x888888
        return Swatch(id: hex, name: hex, dark: value, light: value)
    }

    static func color(for hex: String) -> Color {
        let swatch = swatch(for: hex)
        return Color(uiColor: UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? swatch.dark : swatch.light)
        })
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
