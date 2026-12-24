import Darwin
import Foundation

/// An app the user has open.
struct OpenApp: Sendable, Equatable {
    let pid: pid_t
    let name: String
    let bundlePath: String?
}

/// Adds up processor time and memory per app, counting helper processes towards the app they belong to.
/// Reads only the usage counters and path of the user's own processes, never their contents or arguments.
struct AppUsageSampler {
    private enum Owner: Hashable {
        case app(pid_t)
        case background(String)
    }
    private struct Known {
        let startTime: UInt64
        let owner: Owner
        var cpuTime: UInt64
    }

    private var known: [pid_t: Known] = [:]
    private var openApps: [OpenApp] = []
    private var lastTime: UInt64?

    mutating func reset() {
        known = [:]
        lastTime = nil
    }

    /// The first call after a reset has nothing to compare with, so it reports no processor use.
    mutating func read(openApps: [OpenApp]) -> [AppUsage] {
        if openApps != self.openApps {
            // Who owns what may have changed; the time counters are still good.
            self.openApps = openApps
            known = known.mapValues { Known(startTime: 0, owner: $0.owner, cpuTime: $0.cpuTime) }
        }
        let appsByPID = Dictionary(openApps.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let now = mach_absolute_time()
        let elapsed = lastTime.map { Double(now - $0) * Double(ProcessInfo.processInfo.activeProcessorCount) }

        var current: [pid_t: Known] = [:]
        var totals: [Owner: (cpu: Double, memory: UInt64)] = [:]
        for pid in Self.allProcesses() {
            guard let usage = Self.usage(of: pid) else { continue }
            let cpuTime = usage.ri_user_time &+ usage.ri_system_time
            let last = known[pid]
            let owner = last?.startTime == usage.ri_proc_start_abstime
                ? last!.owner
                : Self.owner(of: pid, appsByPID: appsByPID, openApps: openApps)
            current[pid] = Known(startTime: usage.ri_proc_start_abstime, owner: owner, cpuTime: cpuTime)

            var total = totals[owner] ?? (0, 0)
            if let elapsed, elapsed > 0 {
                // A process that appeared since the last reading spent all of its time since then.
                let before = last.map(\.cpuTime) ?? (usage.ri_proc_start_abstime >= lastTime! ? 0 : cpuTime)
                total.cpu += Double(cpuTime >= before ? cpuTime - before : 0) / elapsed
            }
            total.memory += usage.ri_phys_footprint
            totals[owner] = total
        }
        known = current
        lastTime = now

        return totals.map { owner, total in
            switch owner {
            case .app(let pid):
                AppUsage(pid: pid, name: appsByPID[pid]?.name ?? "", cpu: min(1, total.cpu), memory: total.memory)
            case .background(let name):
                AppUsage(pid: nil, name: name, cpu: min(1, total.cpu), memory: total.memory)
            }
        }
    }

    // MARK: - Ownership

    private static func owner(of pid: pid_t, appsByPID: [pid_t: OpenApp], openApps: [OpenApp]) -> Owner {
        if appsByPID[pid] != nil { return .app(pid) }
        // Helpers that live inside an app's bundle, wherever they were launched from.
        if let path = path(of: pid),
           let app = openApps.first(where: { $0.bundlePath.map { path.hasPrefix($0 + "/") } ?? false }) {
            return .app(app.pid)
        }
        // Tools an app started, such as a shell in Terminal.
        var ancestor = parent(of: pid)
        for _ in 0..<12 {
            guard let candidate = ancestor, candidate > 1 else { break }
            if appsByPID[candidate] != nil { return .app(candidate) }
            ancestor = parent(of: candidate)
        }
        return .background(name(of: pid))
    }

    private static func name(of pid: pid_t) -> String {
        var buffer = [UInt8](repeating: 0, count: Int(MAXCOMLEN) * 2 + 1)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        let name = String(decoding: buffer.prefix(Int(max(0, length))), as: UTF8.self)
        // Pages of Safari and of web views in other apps; the system does not say which.
        return name.hasPrefix("com.apple.WebKit") ? "Web Content" : name
    }

    // MARK: - Process queries

    private static func allProcesses() -> [pid_t] {
        let expected = proc_listallpids(nil, 0)
        guard expected > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(expected) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(Int(max(0, count))).filter { $0 > 0 }
    }

    /// - Returns: nil for processes of the system and other users.
    private static func usage(of pid: pid_t) -> rusage_info_v4? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info : nil
    }

    private static func parent(of pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? pid_t(info.pbi_ppid) : nil
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }
}
