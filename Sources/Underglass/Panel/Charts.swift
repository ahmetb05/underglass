import SwiftUI

/// The recent past of a value, newest on the right. Bars rather than a curve: each is as high as what was measured.
struct HistoryBars: View {
    let history: History
    /// The value at the top edge.
    let ceiling: Double
    let tint: Color

    private static let width: CGFloat = 3
    private static let gap: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            let count = Int((size.width + Self.gap) / (Self.width + Self.gap))
            guard count > 1, ceiling > 0 else { return }
            // The first bar starts at the left edge and the last one ends at the right, on whole pixels.
            let pitch = (size.width - Self.width) / CGFloat(count - 1)
            for (index, value) in history.peaks(count: count).enumerated() {
                guard let value else { continue }
                let height = max(1, (min(1, value / ceiling) * size.height * 2).rounded() / 2)
                let x = (CGFloat(index) * pitch * 2).rounded() / 2
                let bar = CGRect(x: x, y: size.height - height, width: Self.width, height: height)
                context.fill(Path(bar), with: .color(tint.opacity(index == count - 1 ? 1 : 0.78)))
            }
        }
        .modifier(Glow(tint: tint))
        .accessibilityHidden(true)
    }
}

/// The load of every core side by side.
struct CoreBars: View {
    let loads: [Double]
    let tint: Color

    private static let widest: CGFloat = 100
    private static let height: CGFloat = 26

    /// Bars get thinner on Macs with so many cores that they would not fit.
    private var barWidth: CGFloat { min(6, Self.widest / CGFloat(max(1, loads.count)) * 0.75) }

    var body: some View {
        HStack(spacing: barWidth / 3) {
            ForEach(loads.indices, id: \.self) { core in
                Rectangle().fill(tint.opacity(0.16))
                    .overlay(alignment: .bottom) { Rectangle().fill(tint).frame(height: max(1, Self.height * loads[core])) }
                    .frame(width: barWidth, height: Self.height)
            }
        }
        .animation(.smooth(duration: 0.5), value: loads)
        .accessibilityHidden(true)
    }
}

/// How full something is. Several parts share one bar, each a step fainter than the last.
struct LevelBar: View {
    let parts: [Double]
    let tint: Color
    var height: CGFloat = 6

    private static let opacities = [1, 0.55, 0.28]
    static func opacity(ofPart index: Int) -> Double { opacities.indices.contains(index) ? opacities[index] : 0 }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: parts.count > 1 ? 1 : 0) {
                ForEach(parts.indices, id: \.self) { index in
                    Rectangle()
                        .fill(tint.opacity(Self.opacity(ofPart: index)))
                        .frame(width: max(0, proxy.size.width * parts[index]))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.18))
            .clipped()
        }
        .frame(height: height)
        .modifier(Glow(tint: tint))
        .accessibilityHidden(true)
    }
}

/// A little of a chart's color on the glass under it.
private struct Glow: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let tint: Color

    func body(content: Content) -> some View {
        content.shadow(color: tint.opacity(colorScheme == .dark ? 0.22 : 0.42), radius: 5, y: 2)
    }
}
