import AppKit
import SwiftUI

/// One metric in detail.
struct MetricDetail: View {
    let metric: Metric
    @ObservedObject var metrics: MetricsStore
    @ObservedObject var selection: PanelSelection
    let highlight: Namespace.ID
    let onOpenApp: (pid_t) -> Void

    private var readings: Readings { metrics.readings }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            chart
            facts
            if metric.listsApps { apps }
        }
        .font(.system(size: 13))
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(19)
    }

    /// Leads back to the overview.
    private var header: some View {
        Button { selection.toggle(metric) } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 26, height: 26)
                    .background(.primary.opacity(selection.highlighted == .metric(metric) ? 0.16 : 0.08), in: Circle())
                Text(metric.title).font(.system(size: 14))
                Spacer()
                BigNumber(text: metrics.value(of: metric), size: 22)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { selection.highlighted = $0 ? .metric(metric) : nil }
        .accessibilityLabel("\(metric.title), \(metrics.value(of: metric))")
        .accessibilityHint("Goes back")
    }

    @ViewBuilder
    private var chart: some View {
        switch metric {
        case .cpu, .gpu:
            let ceiling = metrics.shareCeiling(of: metric)
            graph(HistoryBars(history: metrics.history(of: metric), ceiling: ceiling, tint: metric.color), peak: Format.percent(metrics.history(of: metric).peak))
        case .network:
            // Received goes up from the middle, sent goes down.
            graph(VStack(spacing: 1) {
                HistoryBars(history: metrics.history(of: .network), ceiling: metrics.networkCeiling, tint: metric.color)
                HistoryBars(history: metrics.uploadHistory, ceiling: metrics.networkCeiling, tint: Metric.gpu.color)
                    .scaleEffect(y: -1)
            }, peak: Format.rate(metrics.networkPeak))
        case .battery:
            let peak = metrics.history(of: .battery).peak
            let ceiling = max(10, (peak / 10).rounded(.up) * 10)
            graph(HistoryBars(history: metrics.history(of: .battery), ceiling: ceiling, tint: metric.color), peak: Format.watts(peak))
        case .memory:
            let memory = readings.memory
            let installed = Double(max(1, memory.installed))
            LevelBar(
                parts: [memory.app, memory.wired, memory.compressed].map { Double($0) / installed },
                tint: metrics.tint(for: .memory), height: 8
            )
        case .disk:
            LevelBar(parts: [readings.disk?.usedShare ?? 0], tint: metrics.tint(for: .disk), height: 8)
        }
    }

    /// - Parameter peak: the highest value in the graph.
    private func graph(_ content: some View, peak: String) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text("Last \(Int(History.span / 60)) minutes")
                Spacer()
                Text("Peak \(peak)")
            }
            .font(.system(size: 12))
            .foregroundStyle(.note)
            content
                .frame(height: 56)
                .overlay(alignment: .bottom) { Rectangle().fill(.primary.opacity(0.1)).frame(height: 0.5) }
        }
    }

    @ViewBuilder
    private var facts: some View {
        VStack(spacing: 5) {
            switch metric {
            case .cpu:
                fact("User", Format.percent(readings.cpu.user))
                fact("System", Format.percent(readings.cpu.system))
                footnote("100% is all \(ProcessInfo.processInfo.activeProcessorCount) cores busy")
            case .gpu:
                fact("Temperature", readings.temperature?.gpu.map(Format.temperature))
            case .memory:
                fact("Apps", Format.memory(readings.memory.app), dot: memoryColor(0))
                fact("Wired", Format.memory(readings.memory.wired), dot: memoryColor(1))
                fact("Compressed", Format.memory(readings.memory.compressed), dot: memoryColor(2))
                fact("Swap used", Format.memory(readings.memory.swap), dot: memoryColor(3))
            case .network:
                fact("Received", Format.storage(Int64(clamping: readings.network.received)), dot: metric.color)
                fact("Sent", Format.storage(Int64(clamping: readings.network.sent)), dot: Metric.gpu.color)
                footnote("Since this Mac started")
            case .disk:
                fact("Used", readings.disk.map { "\(Format.storage($0.used)) of \(Format.storage($0.capacity))" })
                fact("Reading", readings.disk.map { Format.rate($0.read) })
                fact("Writing", readings.disk.map { Format.rate($0.write) })
            case .battery:
                fact(readings.battery?.source == .charging ? "Full in" : "Time left", readings.battery?.minutesLeft.map(Format.duration))
                fact("Power use", readings.watts.map(Format.watts))
                fact("Temperature", readings.temperature?.battery.map(Format.temperature))
                fact("Charge cycles", readings.battery?.cycles.map(String.init))
            }
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.note)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The color of one part of the memory bar; one past the last is clear and only lines up the text.
    private func memoryColor(_ part: Int) -> Color {
        metrics.tint(for: .memory).opacity(LevelBar.opacity(ofPart: part))
    }

    /// - Parameter dot: the color this line explains in the chart above.
    @ViewBuilder
    private func fact(_ title: String, _ value: String?, dot: Color? = nil) -> some View {
        if let value {
            HStack(spacing: 6) {
                if let dot {
                    Circle().fill(dot).frame(width: 7, height: 7)
                }
                Text(title).foregroundStyle(.note)
                Spacer()
                Text(value)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Apps

    private var apps: some View {
        VStack(spacing: 0) {
            let top = metrics.topApps(for: metric)
            // Five lines from the start, so the panel does not jump when the first measurement arrives.
            ForEach(0..<5, id: \.self) { index in
                if index < top.count {
                    appRow(top[index])
                } else {
                    Text(index == 0 ? "Measuring…" : " ")
                        .foregroundStyle(.note)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                }
            }
        }
        .background { HighlightPlate(selection: selection, cornerRadius: { if case .app = $0 { 8 } else { nil } }, namespace: highlight) }
        .padding(.horizontal, -6)
        .padding(.bottom, -4)
    }

    @ViewBuilder
    private func appRow(_ app: AppUsage) -> some View {
        let content = HStack(spacing: 8) {
            AppIcon(pid: app.pid).frame(width: 17, height: 17)
            Text(app.name).lineLimit(1)
            Spacer()
            Text(metric == .cpu ? Format.finePercent(app.cpu) : Format.memory(app.memory)).foregroundStyle(.note)
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
        .contentShape(Rectangle())

        if let pid = app.pid {
            Button { onOpenApp(pid) } label: { content }
                .buttonStyle(.plain)
                .highlightable(.app(app.id), in: selection, namespace: highlight)
                .help("Show \(app.name)")
        } else {
            content
        }
    }
}

private struct AppIcon: View {
    let pid: pid_t?

    var body: some View {
        if let icon = pid.flatMap(NSRunningApplication.init(processIdentifier:))?.icon {
            Image(nsImage: icon).resizable()
        } else {
            Image(systemName: "gearshape").foregroundStyle(.note)
        }
    }
}
