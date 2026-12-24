import SwiftUI

/// The panel: one sheet of glass with every metric on it, or with one of them in detail.
struct PanelView: View {
    @ObservedObject var metrics: MetricsStore
    @ObservedObject var selection: PanelSelection
    let onOpenApp: (pid_t) -> Void
    let onOpenSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var highlight

    static let width: CGFloat = 278
    static let maximumHeight: CGFloat = 480
    /// Room around the glass for its shadow.
    static let margin: CGFloat = 44

    private static let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)

    var body: some View {
        ZStack(alignment: .top) {
            if let metric = selection.opened {
                MetricDetail(metric: metric, metrics: metrics, selection: selection, highlight: highlight, onOpenApp: onOpenApp)
                    .transition(Self.swap)
            } else {
                Overview(metrics: metrics, selection: selection, highlight: highlight, onOpenSettings: onOpenSettings)
                    .transition(Self.swap)
            }
        }
        .frame(width: Self.width)
        .clipShape(Self.shape)
        .modifier(SheetGlass(shape: Self.shape))
        .padding(Self.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .transaction { if reduceMotion { $0.animation = nil } }
    }

    /// What leaves goes quickly, so two layouts are never readable on top of each other.
    private static let swap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.06)),
        removal: .opacity.animation(.easeOut(duration: 0.1))
    )
}
