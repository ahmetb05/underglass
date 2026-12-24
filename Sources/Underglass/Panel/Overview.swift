import SwiftUI

/// Every metric at a glance, grouped by space alone.
struct Overview: View {
    @ObservedObject var metrics: MetricsStore
    let selection: PanelSelection
    let highlight: Namespace.ID
    let onOpenSettings: () -> Void

    /// Follows the corner of the glass, 7 points further in.
    private static let cornerRadius: CGFloat = 19

    var body: some View {
        VStack(spacing: 0) {
            ForEach(metrics.overviewRows, id: \.self) { row in
                HStack(spacing: 0) { ForEach(row, content: section) }
            }
            settings
        }
        .background { HighlightPlate(selection: selection, cornerRadius: { _ in Self.cornerRadius }, namespace: highlight) }
        .padding(6)
    }

    private func section(_ metric: Metric) -> some View {
        Button { selection.toggle(metric) } label: {
            content(of: metric)
                .padding(.horizontal, 13)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .highlightable(.metric(metric), in: selection, namespace: highlight)
        .accessibilityLabel([metric.title, spokenValue(of: metric), metrics.caption(for: metric)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Shows details")
    }

    private var settings: some View {
        Button(action: onOpenSettings) {
            HStack {
                Text("Settings…").font(.system(size: 14))
                Spacer()
                note("⌘,")
            }
            .padding(.horizontal, 13)
            .frame(height: 35)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .highlightable(.settings, in: selection, namespace: highlight)
    }

    private func spokenValue(of metric: Metric) -> String {
        let network = metrics.readings.network
        return metric == .network
            ? "\(Format.rate(network.download)) down, \(Format.rate(network.upload)) up" : metrics.value(of: metric)
    }

    // MARK: - Sections

    @ViewBuilder
    private func content(of metric: Metric) -> some View {
        switch metric {
        case .cpu: processor
        case .network: network
        case .gpu: compact(metric) { graph(of: metric) }
        case .memory, .disk, .battery:
            compact(metric) {
                VStack(alignment: .leading, spacing: 5) {
                    LevelBar(parts: [metrics.level(of: metric)], tint: metrics.tint(for: metric))
                    note(metrics.caption(for: metric) ?? " ")
                }
            }
        }
    }

    private var processor: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(Metric.cpu.title).font(.system(size: 14))
                metrics.caption(for: .cpu).map(note)
                Spacer(minLength: 0)
                BigNumber(text: metrics.value(of: .cpu), size: 28)
            }
            HStack(alignment: .bottom, spacing: 12) {
                graph(of: .cpu).frame(height: 37)
                if let cores = metrics.readings.cores { CoreBars(loads: cores, tint: Metric.cpu.color) }
            }
        }
    }

    private var network: some View {
        HStack(spacing: 24) {
            rate("Down", metrics.readings.network.download)
            rate("Up", metrics.readings.network.upload)
        }
    }

    private func rate(_ title: String, _ bytesPerSecond: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title).fixedSize()
            Spacer(minLength: 0)
            Text(Format.rate(bytesPerSecond)).monospacedDigit().foregroundStyle(.note).minimumScaleFactor(0.75)
        }
        .font(.system(size: 14))
        .lineLimit(1)
    }

    /// Half the width of the panel.
    private func compact(_ metric: Metric, @ViewBuilder chart: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(metric.title).font(.system(size: 14))
                Spacer(minLength: 0)
                BigNumber(text: metrics.value(of: metric), size: 16)
            }
            chart().frame(height: 27)
        }
    }

    private func graph(of metric: Metric) -> some View {
        HistoryBars(history: metrics.history(of: metric), ceiling: metrics.shareCeiling(of: metric), tint: metric.color)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(.note)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

/// A reading set large. Large digits need tighter spacing than the system gives them.
struct BigNumber: View {
    let text: String
    let size: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: size))
            .monospacedDigit()
            .tracking(-size * 0.015)
            .lineLimit(1)
            .fixedSize() // the reading matters more than whatever is next to it
    }
}

// MARK: - What each metric says

extension MetricsStore {
    /// How the overview is laid out. A metric whose neighbor this Mac does not have takes the whole row.
    var overviewRows: [[Metric]] {
        [[.cpu], [.memory, .gpu], [.network], [.battery, .disk]]
            .map { $0.filter(available.contains) }
            .filter { !$0.isEmpty }
    }

    func history(of metric: Metric) -> History { history[metric] ?? History() }

    /// The top of a processor graph. Zooms in on light load in fixed steps, so the scale does not wander.
    func shareCeiling(of metric: Metric) -> Double {
        let peak = history(of: metric).peak
        return [0.25, 0.5].first { peak < $0 } ?? 1
    }

    /// Quiet traffic should look quiet, so the graph never zooms in further than this.
    var networkCeiling: Double { max(100_000, networkPeak) * 1.1 }

    var networkPeak: Double { max(history(of: .network).peak, uploadHistory.peak) }

    func topApps(for metric: Metric) -> [AppUsage] {
        let apps = readings.apps ?? []
        let sorted = metric == .cpu ? apps.sorted { $0.cpu > $1.cpu } : apps.sorted { $0.memory > $1.memory }
        return Array(sorted.prefix(5))
    }

    /// The color of the metric, until something needs attention.
    func tint(for metric: Metric) -> Color {
        let needsAttention = switch metric {
        case .memory: readings.memory.pressure != .normal
        case .disk: readings.disk.map { $0.capacity > 0 && $0.usedShare > 0.9 } ?? false
        case .battery: readings.battery.map { $0.source == .battery && $0.level <= 0.2 } ?? false
        default: false
        }
        return needsAttention ? .attention : metric.color
    }

    func value(of metric: Metric) -> String {
        switch metric {
        case .cpu: Format.percent(readings.cpu.total)
        case .gpu: Format.percent(readings.gpu ?? 0)
        case .memory: Format.percent(readings.memory.usedShare)
        case .network: Format.rate(readings.network.download)
        case .disk: readings.disk.map { Format.storage($0.available) } ?? "–"
        case .battery: readings.battery.map { Format.percent($0.level) } ?? "–"
        }
    }

    func caption(for metric: Metric) -> String? {
        switch metric {
        case .cpu: readings.temperature?.cpu.map(Format.temperature)
        case .gpu: readings.temperature?.gpu.map(Format.temperature)
        case .memory: "\(Format.memory(readings.memory.used)) of \(Format.memory(readings.memory.installed))"
        case .network: readings.network.interface
        case .disk: readings.disk.map { "free of \(Format.storage($0.capacity))" }
        case .battery: readings.battery.map(batteryCaption)
        }
    }

    /// How full it is, 0...1.
    func level(of metric: Metric) -> Double {
        switch metric {
        case .memory: readings.memory.usedShare
        case .disk: readings.disk?.usedShare ?? 0
        case .battery: readings.battery?.level ?? 0
        case .cpu, .gpu, .network: 0
        }
    }

    private func batteryCaption(_ battery: BatteryReading) -> String {
        let time = battery.minutesLeft.map(Format.duration)
        return switch battery.source {
        case .charging: time.map { "Full in \($0)" } ?? "Charging"
        case .adapter: "Plugged in"
        case .battery: time.map { "\($0) left" } ?? "On battery"
        }
    }
}
