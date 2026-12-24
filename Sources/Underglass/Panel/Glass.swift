import AppKit
import SwiftUI

enum PanelMotion {
    /// The panel changing from the overview to one metric or back. One spring for the glass and everything on it.
    static let resize = Animation.spring(duration: 0.38, bounce: 0.1)
    static let highlight = Animation.spring(duration: 0.24, bounce: 0.08)
}

/// The sheet of Liquid Glass everything is on, lit the way Glide's is, or its closest relative before macOS 26.
///
/// The clear variant refracts what is behind it but leaves text behind it sharp. `BackdropBlur` softens the middle and
/// stops short of the rim, which stays clear.
struct SheetGlass: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var isOpaque
    let shape: RoundedRectangle

    private var isDark: Bool { colorScheme == .dark }

    func body(content: Content) -> some View {
        if isOpaque {
            content
                .background { shape.fill(Color(nsColor: .windowBackgroundColor)) }
                .background { DropShadow(shape: shape) }
        } else if #available(macOS 26.0, *) {
            content
                .background {
                    ZStack {
                        BackdropBlur(radius: 9, tone: isDark ? .dark : .light)
                            .id(isDark)
                            .mask { shape.inset(by: 3).fill(.black).blur(radius: 2) }
                        light
                    }
                }
                .glassEffect(.clear.tint(isDark ? .black.opacity(0.12) : .white.opacity(0.2)), in: shape)
                .background { DropShadow(shape: shape) }
        } else {
            content
                .background {
                    ZStack {
                        MenuMaterial().clipShape(shape)
                        light
                    }
                }
                .background { DropShadow(shape: shape) }
        }
    }

    @ViewBuilder
    private var light: some View {
        shape.fill(shade)
        // Glass has only the color of what is behind it, which over a gray window is none. This keeps a trace.
        shape.fill(Color.sheetWash).opacity(isDark ? 0.24 : 0.22)
        shape.strokeBorder(rim, lineWidth: 0.75)
    }

    /// Deepest at the top and lifting towards the bottom, as in Spotlight. Keeps text legible over anything.
    private var shade: LinearGradient {
        let color: Color = isDark ? .black : .white
        let strength = isDark ? 1 : 0.95
        return LinearGradient(
            stops: [(0, 0.80), (0.25, 0.68), (0.55, 0.56), (1, 0.42)].map { location, opacity in
                .init(color: color.opacity(opacity * strength), location: location)
            },
            startPoint: .top, endPoint: .bottom
        )
    }

    /// Light caught by the edge: a faint line on top, a bright one along the bottom.
    private var rim: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(isDark ? 0.12 : 0.7), location: 0),
                .init(color: .white.opacity(isDark ? 0.05 : 0.3), location: 0.35),
                .init(color: .white.opacity(isDark ? 0.07 : 0.4), location: 0.75),
                .init(color: .white.opacity(isDark ? 0.2 : 0.9), location: 1),
            ],
            startPoint: .top, endPoint: .bottom
        )
    }
}

/// Shadow around a see-through shape: only the part outside it, so it never darkens the glass itself.
private struct DropShadow: View {
    let shape: RoundedRectangle

    var body: some View {
        ZStack {
            shape.fill(.black)
                .shadow(color: .black.opacity(0.36), radius: 17, y: 9)
                .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
            shape.fill(.black).blendMode(.destinationOut)
        }
        .compositingGroup()
        .allowsHitTesting(false)
    }
}

/// Plain gaussian blur of everything behind the view, without the milky veil every system material adds.
/// Built on Core Animation's private backdrop layer; falls back to the thinnest system material.
private struct BackdropBlur: NSViewRepresentable {
    /// Remaps what is behind: `gain` and `lift` pull black and white towards the middle so text stays legible on
    /// both, `saturation` keeps colours alive through that instead of letting them go gray.
    struct Tone {
        var gain: Float
        var lift: Float
        var saturation: Float
        static let dark = Tone(gain: 0.56, lift: 0.10, saturation: 2.2)
        /// Lifted far enough that a dark window behind gives white frosted glass rather than a gray slab.
        static let light = Tone(gain: 0.40, lift: 0.62, saturation: 2.3)
    }

    let radius: CGFloat
    let tone: Tone

    func makeNSView(context: Context) -> NSView {
        guard let layerClass = NSClassFromString("CABackdropLayer") as? CALayer.Type,
              let blur = Self.filter("gaussianBlur") else {
            let view = NSVisualEffectView()
            view.material = .hudWindow
            view.state = .active
            return view
        }
        blur.setValue(radius, forKey: "inputRadius")
        blur.setValue(true, forKey: "inputNormalizeEdges")
        let view = NSView()
        let backdrop = layerClass.init()
        backdrop.setValue(true, forKey: "windowServerAware")
        backdrop.filters = [blur, Self.toneFilter(tone)].compactMap { $0 }
        view.layer = backdrop
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    /// A 4x5 colour matrix, laid out like Core Animation's `CAColorMatrix`.
    private static func toneFilter(_ tone: Tone) -> NSObject? {
        guard let filter = filter("colorMatrix") else { return nil }
        let luma: [Float] = [0.2126, 0.7152, 0.0722]
        var matrix = [Float](repeating: 0, count: 20)
        for row in 0..<3 {
            for column in 0..<3 {
                let keep: Float = row == column ? tone.saturation : 0
                matrix[row * 5 + column] = tone.gain * (luma[column] * (1 - tone.saturation) + keep)
            }
            matrix[row * 5 + 4] = tone.lift
        }
        matrix[18] = 1
        let value = matrix.withUnsafeBytes {
            NSValue(bytes: $0.baseAddress!, objCType: "{CAColorMatrix=ffffffffffffffffffff}")
        }
        filter.setValue(value, forKey: "inputColorMatrix")
        return filter
    }

    private static func filter(_ type: String) -> NSObject? {
        let make = NSSelectorFromString("filterWithType:")
        guard let filterClass = NSClassFromString("CAFilter") as? NSObject.Type, filterClass.responds(to: make) else {
            return nil
        }
        return filterClass.perform(make, with: type)?.takeUnretainedValue() as? NSObject
    }
}

private struct MenuMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .menu
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

// MARK: - Highlight

extension View {
    /// Makes this something the highlight can be on. Neighbors have to touch: over a gap between them nothing would be
    /// highlighted, and the plate would blink on the way across.
    func highlightable(_ row: PanelRow, in selection: PanelSelection, namespace: Namespace.ID) -> some View {
        contentShape(Rectangle())
            .matchedGeometryEffect(id: row, in: namespace)
            .onHover { inside in
                if inside {
                    selection.highlighted = row
                } else if selection.highlighted == row {
                    selection.highlighted = nil
                }
            }
    }
}

/// Marks what is under the pointer or picked with the arrow keys: a lighter patch of glass. There is one, behind
/// everything it can mark, and it glides from one thing to the next.
struct HighlightPlate: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var selection: PanelSelection
    /// Where the plate goes for a row; nil where the row shows its highlight itself.
    let cornerRadius: (PanelRow) -> CGFloat?
    let namespace: Namespace.ID

    var body: some View {
        ZStack {
            if let row = selection.highlighted, let cornerRadius = cornerRadius(row) {
                plate(cornerRadius: cornerRadius)
                    .padding(1)
                    .matchedGeometryEffect(id: row, in: namespace, isSource: false)
                    .transition(.opacity)
            }
        }
        .animation(PanelMotion.highlight, value: selection.highlighted)
        .allowsHitTesting(false)
    }

    private func plate(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = colorScheme == .dark
        return shape
            .fill(.white.opacity(isDark ? 0.09 : 0.62))
            .overlay { shape.strokeBorder(.white.opacity(isDark ? 0.06 : 0.55), lineWidth: 0.75) }
            .shadow(color: .black.opacity(isDark ? 0 : 0.10), radius: 5, y: 2)
    }
}
