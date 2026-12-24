import Darwin
import Foundation
import IOKit
import IOKit.ps
import SystemConfiguration

/// Reads the Mac's own counters. Everything here is read-only, needs no permission and starts no other process.
/// An actor, so readings never run on the main thread and never overlap.
actor SystemSampler {
    enum Detail: Sendable {
        /// What the menu bar and the graphs need while the panel is closed.
        case background
        /// Everything the panel shows. `apps` adds the per-app breakdown, given the apps that are open.
        case panel(apps: [OpenApp]?)
    }

    private let sensors = HardwareSensors()
    private var appUsage = AppUsageSampler()
    private let pageSize = UInt64(sysconf(_SC_PAGESIZE))
    private let installedMemory = ProcessInfo.processInfo.physicalMemory
    private let gpuService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
    private let diskService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"))
    private let batteryService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))

    private var cpuTicks: (busyUser: UInt32, busySystem: UInt32, idle: UInt32)?
    private var cpu = CPUReading()
    private var coreTicks: [(busy: UInt32, idle: UInt32)] = []
    private var cores: [Double] = []
    private var networkRate = RateMeter()
    private var diskRate = RateMeter()
    private var interfaceNames: [String: String] = [:]
    private var capacity: (total: Int64, available: Int64, time: TimeInterval)?

    func read(_ detail: Detail) -> Readings {
        var readings = Readings(time: ProcessInfo.processInfo.systemUptime)
        readings.cpu = readCPU()
        readings.memory = readMemory()
        readings.gpu = readGPU()
        readings.network = readNetwork(at: readings.time)
        readings.watts = sensors.watts()

        if case .panel(let apps) = detail {
            readings.cores = readCores()
            readings.disk = readDisk(at: readings.time)
            readings.battery = readBattery()
            readings.temperature = sensors.temperatures()
            if let apps {
                readings.apps = appUsage.read(openApps: apps)
            } else {
                appUsage.reset()
            }
        }
        return readings
    }

    /// Lets go of what only the open panel needs.
    func panelDidClose() {
        appUsage.reset()
        sensors.releaseTemperatureSensors()
        diskRate = RateMeter()
        coreTicks = []
    }

    // MARK: - Processor, graphics, memory

    private func readCPU() -> CPUReading {
        var load = host_cpu_load_info_data_t()
        guard hostStatistics(HOST_CPU_LOAD_INFO, into: &load) else { return cpu }

        let now = (
            busyUser: load.cpu_ticks.0 &+ load.cpu_ticks.3,
            busySystem: load.cpu_ticks.1,
            idle: load.cpu_ticks.2
        )
        guard let last = cpuTicks else {
            cpuTicks = now
            return cpu
        }
        let user = Double(now.busyUser &- last.busyUser)
        let system = Double(now.busySystem &- last.busySystem)
        let total = user + system + Double(now.idle &- last.idle)
        // Too short a stretch says nothing about load; keep the last answer and measure over a longer one.
        guard total >= 100 else { return cpu }
        cpuTicks = now
        cpu = CPUReading(user: user / total, system: system / total)
        return cpu
    }

    private func readCores() -> [Double]? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var length: mach_msg_type_number_t = 0
        guard host_processor_info(Self.host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &length) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            let size = vm_size_t(length) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), size)
        }
        let now = (0..<Int(count)).map { core -> (busy: UInt32, idle: UInt32) in
            func ticks(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[core * Int(CPU_STATE_MAX) + Int(state)]) }
            return (ticks(CPU_STATE_USER) &+ ticks(CPU_STATE_SYSTEM) &+ ticks(CPU_STATE_NICE), ticks(CPU_STATE_IDLE))
        }
        guard coreTicks.count == now.count else {
            coreTicks = now
            cores = cores.count == now.count ? cores : Array(repeating: 0, count: now.count)
            return cores
        }
        // Too short a stretch says nothing about load.
        guard zip(now, coreTicks).allSatisfy({ ($0.busy &- $1.busy) &+ ($0.idle &- $1.idle) >= 20 }) else { return cores }
        cores = zip(now, coreTicks).map { new, old in
            let busy = Double(new.busy &- old.busy)
            return busy / (busy + Double(new.idle &- old.idle))
        }
        coreTicks = now
        return cores
    }

    private func readGPU() -> Double? {
        guard let statistics = property("PerformanceStatistics", of: gpuService) as? [String: Any],
              let percent = statistics["Device Utilization %"] as? Int else { return nil }
        return min(1, max(0, Double(percent) / 100))
    }

    private func readMemory() -> MemoryReading {
        var pages = vm_statistics64_data_t()
        var reading = MemoryReading(installed: installedMemory)
        guard hostStatistics(HOST_VM_INFO64, into: &pages) else { return reading }

        // The same split Activity Monitor shows: cached files count as free.
        let appPages = max(0, Int64(pages.internal_page_count) - Int64(pages.purgeable_count))
        reading.app = UInt64(appPages) * pageSize
        reading.wired = UInt64(pages.wire_count) * pageSize
        reading.compressed = UInt64(pages.compressor_page_count) * pageSize

        var swap = xsw_usage()
        if systemValue("vm.swapusage", into: &swap) { reading.swap = swap.xsu_used }
        var level: Int32 = 1
        if systemValue("kern.memorystatus_vm_pressure_level", into: &level) {
            reading.pressure = level >= 4 ? .critical : level >= 2 ? .elevated : .normal
        }
        return reading
    }

    // MARK: - Network, disk, battery

    /// Totals over the physical interfaces only, so traffic inside a VPN tunnel is not counted twice.
    private func readNetwork(at time: TimeInterval) -> NetworkReading {
        var query: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&query, UInt32(query.count), nil, &length, nil, 0) == 0, length > 0 else { return NetworkReading() }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&query, UInt32(query.count), &buffer, &length, nil, 0) == 0 else { return NetworkReading() }

        var reading = NetworkReading()
        var busiest: (name: String, bytes: UInt64)?
        buffer.withUnsafeBytes { bytes in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { break }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(message.ifm_index), &nameBuffer) != nil {
                        let name = String(decoding: nameBuffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
                        if name.hasPrefix("en") || name.hasPrefix("pdp_ip") {
                            let total = message.ifm_data.ifi_ibytes &+ message.ifm_data.ifi_obytes
                            reading.received &+= message.ifm_data.ifi_ibytes
                            reading.sent &+= message.ifm_data.ifi_obytes
                            if total > busiest?.bytes ?? 0 { busiest = (name, total) }
                        }
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        (reading.download, reading.upload) = networkRate.rates(reading.received, reading.sent, at: time)
        reading.interface = busiest.map { displayName(ofInterface: $0.name) }
        return reading
    }

    /// "Wi-Fi" rather than "en0".
    private func displayName(ofInterface bsdName: String) -> String {
        if let known = interfaceNames[bsdName] { return known }
        let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        let match = interfaces.first { SCNetworkInterfaceGetBSDName($0) as String? == bsdName }
        let name = match.flatMap { SCNetworkInterfaceGetLocalizedDisplayName($0) as String? } ?? bsdName
        interfaceNames[bsdName] = name
        return name
    }

    private func readDisk(at time: TimeInterval) -> DiskReading {
        // Asking for free space is by far the slowest reading here, and the answer barely moves.
        if time - (capacity?.time ?? -.infinity) > 30 {
            let values = try? URL(fileURLWithPath: "/").resourceValues(
                forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
            )
            capacity = (
                Int64(values?.volumeTotalCapacity ?? 0),
                values?.volumeAvailableCapacityForImportantUsage ?? 0,
                time
            )
        }
        var reading = DiskReading(capacity: capacity?.total ?? 0, available: capacity?.available ?? 0)
        if let statistics = property("Statistics", of: diskService) as? [String: Any],
           let read = statistics["Bytes (Read)"] as? UInt64, let written = statistics["Bytes (Write)"] as? UInt64 {
            (reading.read, reading.write) = diskRate.rates(read, written, at: time)
        }
        return reading
    }

    /// - Returns: nil on Macs without a battery.
    private func readBattery() -> BatteryReading? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let charge = details[kIOPSCurrentCapacityKey] as? Int,
                  let full = details[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }

            let isCharging = details[kIOPSIsChargingKey] as? Bool ?? false
            let isPluggedIn = details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let minutes = details[isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            return BatteryReading(
                level: min(1, Double(charge) / Double(full)),
                source: isCharging ? .charging : isPluggedIn ? .adapter : .battery,
                minutesLeft: isCharging || !isPluggedIn ? minutes.flatMap { $0 > 0 ? $0 : nil } : nil,
                cycles: property("CycleCount", of: batteryService) as? Int
            )
        }
        return nil
    }

    // MARK: - Kernel helpers

    private func hostStatistics<T: BitwiseCopyable>(_ flavor: Int32, into value: inout T) -> Bool {
        var count = mach_msg_type_number_t(MemoryLayout<T>.size / MemoryLayout<integer_t>.size)
        return withUnsafeMutablePointer(to: &value) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(Self.host, flavor, $0, &count)
            }
        } == KERN_SUCCESS
    }

    /// Asked for once: every call to `mach_host_self` hands out another reference.
    private static let host = mach_host_self()

    private func systemValue<T: BitwiseCopyable>(_ name: String, into value: inout T) -> Bool {
        var size = MemoryLayout<T>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0
    }

    private func property(_ key: String, of service: io_service_t) -> Any? {
        guard service != 0 else { return nil }
        return IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}

/// Turns two ever-growing byte counters into bytes per second.
private struct RateMeter {
    private var last: (first: UInt64, second: UInt64, time: TimeInterval)?
    private var rates = (0.0, 0.0)

    mutating func rates(_ first: UInt64, _ second: UInt64, at time: TimeInterval) -> (Double, Double) {
        guard let last else {
            self.last = (first, second, time)
            return rates
        }
        let elapsed = time - last.time
        guard elapsed >= 0.5 else { return rates }
        // A counter that went backwards means an interface or drive went away.
        rates = (
            first >= last.first ? Double(first - last.first) / elapsed : 0,
            second >= last.second ? Double(second - last.second) / elapsed : 0
        )
        self.last = (first, second, time)
        return rates
    }
}
