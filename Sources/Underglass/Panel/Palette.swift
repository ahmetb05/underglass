import AppKit
import SwiftUI

/// The colors on the glass. The glass and the text have none of their own: color belongs to the charts.
extension Metric {
    var color: Color {
        switch self {
        case .cpu: Color(light: 0x0A6CFF, dark: 0x458FEA)
        case .gpu: Color(light: 0x7A3DF0, dark: 0x9878E6)
        case .memory: Color(light: 0x00A884, dark: 0x2ABF9E)
        case .network: Color(light: 0x0B8FD6, dark: 0x3CA9DE)
        case .battery: Color(light: 0x2FB344, dark: 0x45BF5C)
        case .disk: Color(light: 0xF08A00, dark: 0xE09A38)
        }
    }
}

extension Color {
    /// Something is running out.
    static let attention = Color(light: 0xE5342B, dark: 0xEA5A51)

    /// From cool blue at the upper right to mint at the lower left.
    static let sheetWash = LinearGradient(
        stops: [
            .init(color: Color(light: 0xB4D8FA, dark: 0x6B8EAB), location: 0),
            .init(color: Color(light: 0x41D29B, dark: 0x0A925E), location: 0.75),
        ],
        startPoint: .topTrailing, endPoint: .bottomLeading
    )
}

extension ShapeStyle where Self == Color {
    static var note: Color { shade(light: 0.6, dark: 0.76) }

    /// Black on light glass, white on dark. Fixed colors: the system's own fade further on dark glass.
    private static func shade(light: Double, dark: Double) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.isDark ? NSColor(white: 1, alpha: dark) : NSColor(white: 0, alpha: light) })
    }
}

private extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

private extension Color {
    init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1
            )
        })
    }
}
