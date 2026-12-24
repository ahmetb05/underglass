import Foundation

/// Shares of total processor time, 0...1.
struct CPUReading: Sendable, Equatable {
    var user = 0.0
    var system = 0.0
    var total: Double { min(1, user + system) }
}

struct MemoryReading: Sendable, Equatable {
    enum Pressure: Sendable { case normal, elevated, critical }

    var app: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    var installed: UInt64 = 0
    var swap: UInt64 = 0
    var pressure = Pressure.normal

    var used: UInt64 { app + wired + compressed }
    var usedShare: Double { installed > 0 ? min(1, Double(used) / Double(installed)) : 0 }
}

/// Rates are bytes per second; totals count from when the Mac started.
struct NetworkReading: Sendable, Equatable {
    var download = 0.0
    var upload = 0.0
    var received: UInt64 = 0
    var sent: UInt64 = 0
    var interface: String?
}

struct DiskReading: Sendable, Equatable {
    var capacity: Int64 = 0
    var available: Int64 = 0
    var read = 0.0
    var write = 0.0

    var used: Int64 { max(0, capacity - available) }
    var usedShare: Double { capacity > 0 ? Double(used) / Double(capacity) : 0 }
}

struct BatteryReading: Sendable, Equatable {
    enum Source: Sendable { case battery, charging, adapter }

    /// 0...1
    var level = 0.0
    var source = Source.adapter
    /// Until empty on battery, until full while charging.
    var minutesLeft: Int?
    var cycles: Int?
}

/// Degrees Celsius.
struct TemperatureReading: Sendable, Equatable {
    var cpu: Double?
    var gpu: Double?
    var battery: Double?
}

struct AppUsage: Identifiable, Sendable, Equatable {
    /// The app's process, or nil for background processes that belong to no open app.
    let pid: pid_t?
    let name: String
    /// Share of total processor time, 0...1.
    var cpu: Double
    var memory: UInt64

    var id: String { pid.map(String.init) ?? name }
}

/// Everything read in one pass. Nil means "not read this time".
struct Readings: Sendable {
    /// Seconds since the Mac started.
    var time: TimeInterval = 0
    var cpu = CPUReading()
    /// Load of every core, 0...1. Nil unless the panel is open.
    var cores: [Double]?
    var memory = MemoryReading()
    var gpu: Double?
    var network = NetworkReading()
    var watts: Double?
    var disk: DiskReading?
    var battery: BatteryReading?
    var temperature: TemperatureReading?
    var apps: [AppUsage]?
}
