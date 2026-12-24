import AppKit
import Combine

/// Holds the latest readings and decides when to take new ones.
///
/// There is a single loop. With the panel closed it wakes every few seconds, at a moment the system picks, for the
/// cheap readings only; with the panel open it runs every two seconds; with the display asleep it does not run.
@MainActor
final class MetricsStore: ObservableObject {
    // Not @Published: that would rebuild the hidden panel at every reading. `apply` announces changes instead,
    // and only while the panel is open.
    private(set) var readings = Readings()
    private(set) var history: [Metric: History] = [:]
    private(set) var uploadHistory = History()

    /// Metrics this Mac has. Desktop Macs have no battery to show.
    private(set) var available = Metric.allCases

    /// Called after every reading, panel open or not.
    var onReading: ((Readings) -> Void)?

    private let sampler = SystemSampler()
    private let preferences: Preferences
    private var loop: Task<Void, Never>?
    private var isPanelOpen = false
    private var isDisplayAsleep = false
    private var needsApps = false
    private var subscriptions: Set<AnyCancellable> = []

    private static let panelInterval = Duration.seconds(2)
    /// How long processor time has to add up before "per app" means anything.
    private static let firstAppInterval = Duration.seconds(1)

    init(preferences: Preferences) {
        self.preferences = preferences
        observeSystem()
        restart()
    }

    func panelDidOpen() {
        isPanelOpen = true
        objectWillChange.send()
        restart()
    }

    func panelDidClose() {
        isPanelOpen = false
        needsApps = false
        readings.apps = nil
        restart()
        Task { [sampler] in await sampler.panelDidClose() }
    }

    /// Per-app usage is only worked out while something shows it.
    func setNeedsApps(_ needed: Bool) {
        guard needed != needsApps else { return }
        needsApps = needed
        objectWillChange.send()
        if !needed { readings.apps = nil }
        restart()
    }

    // MARK: - Reading

    private func restart() {
        loop?.cancel()
        loop = nil
        guard !isDisplayAsleep else { return }

        var isWarmingUp = needsApps
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let pause = await self?.read(isWarmingUp: isWarmingUp) else { return }
                isWarmingUp = false
                try? await Task.sleep(for: pause.interval, tolerance: pause.tolerance)
            }
        }
    }

    /// Takes one reading.
    /// - Returns: how long to wait before the next.
    private func read(isWarmingUp: Bool) async -> (interval: Duration, tolerance: Duration) {
        let detail: SystemSampler.Detail = isPanelOpen ? .panel(apps: needsApps ? openApps() : nil) : .background
        var new = await sampler.read(detail)
        if !Task.isCancelled {
            // The first pass has no processor time to compare with; showing zeroes would be a lie.
            if isWarmingUp { new.apps = nil }
            apply(new)
        }
        if isPanelOpen {
            return (isWarmingUp ? Self.firstAppInterval : Self.panelInterval, .milliseconds(200))
        }
        let seconds = preferences.refreshInterval * (ProcessInfo.processInfo.isLowPowerModeEnabled ? 2 : 1)
        return (.seconds(seconds), .seconds(seconds * 0.1))
    }

    private func apply(_ new: Readings) {
        if isPanelOpen { objectWillChange.send() }
        // The very first reading has nothing to compare with and says 0; a busy Mac never truly does.
        if new.cpu.total > 0 { record(new.cpu.total, for: .cpu, at: new.time) }
        record(new.memory.usedShare, for: .memory, at: new.time)
        record(new.network.download, for: .network, at: new.time)
        uploadHistory.append(new.network.upload, at: new.time)
        if let gpu = new.gpu { record(gpu, for: .gpu, at: new.time) }
        if let watts = new.watts { record(watts, for: .battery, at: new.time) }
        if isPanelOpen {
            let shown = Metric.allCases.filter { metric in
                switch metric {
                case .battery: new.battery != nil
                case .gpu: new.gpu != nil
                default: true
                }
            }
            available = shown
        }
        readings = new
        onReading?(new)
    }

    private func record(_ value: Double, for metric: Metric, at time: TimeInterval) {
        history[metric, default: History()].append(value, at: time)
    }

    private func openApps() -> [OpenApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy != .prohibited, app.processIdentifier > 0 else { return nil }
            return OpenApp(
                pid: app.processIdentifier,
                name: Self.name(of: app),
                bundlePath: app.bundleURL?.path
            )
        }
    }

    /// Some apps have no display name, or none while they start and quit.
    private static func name(of app: NSRunningApplication) -> String {
        let file = app.bundleURL?.deletingPathExtension() ?? app.executableURL
        return [app.localizedName, file?.lastPathComponent].compactMap { $0 }.first { !$0.isEmpty } ?? "Unknown"
    }

    // MARK: - System events

    private func observeSystem() {
        let workspace = NSWorkspace.shared.notificationCenter
        let asleep = [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification]
        let awake = [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification]
        for name in asleep {
            workspace.publisher(for: name).sink { [weak self] _ in self?.setDisplayAsleep(true) }.store(in: &subscriptions)
        }
        for name in awake {
            workspace.publisher(for: name).sink { [weak self] _ in self?.setDisplayAsleep(false) }.store(in: &subscriptions)
        }
        preferences.$refreshInterval.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.restart() }
            .store(in: &subscriptions)
    }

    private func setDisplayAsleep(_ asleep: Bool) {
        guard asleep != isDisplayAsleep else { return }
        isDisplayAsleep = asleep
        if !asleep {
            // A line drawn across the time asleep would show readings nobody took.
            history = [:]
            uploadHistory = History()
        }
        restart()
    }
}
