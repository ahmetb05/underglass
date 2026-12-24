/// The things Underglass measures, in the order they are listed.
enum Metric: String, CaseIterable, Identifiable, Sendable {
    case cpu, gpu, memory, network, disk, battery

    var id: Self { self }

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "Memory"
        case .network: "Network"
        case .disk: "Disk"
        case .battery: "Battery"
        }
    }

    /// Whether opening this metric lists the apps behind it.
    var listsApps: Bool { self == .cpu || self == .memory }
}
