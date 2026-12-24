import Foundation
import IOKit

/// Power draw and temperatures, straight from the hardware sensors.
///
/// Apple offers no public API for either, so everything that relies on private interfaces is kept in this one file.
/// If one of them ever disappears, the matching reading becomes nil and the rest of the app carries on.
final class HardwareSensors {
    private let controller = PowerController()
    private var thermometers: Thermometers?

    /// What the Mac is using right now, in watts.
    func watts() -> Double? { controller.watts() }

    func temperatures() -> TemperatureReading {
        if thermometers == nil { thermometers = Thermometers() }
        return thermometers?.read() ?? TemperatureReading()
    }

    /// Finding the thermometers is slow, so they are kept while the panel is open and let go after.
    func releaseTemperatureSensors() { thermometers = nil }
}

// MARK: - Power

/// Reads values from the System Management Controller. Only ever asks for values; never sets one.
private final class PowerController {
    /// The controller's message format: 80 bytes, laid out as its driver expects.
    private struct Message {
        var key: UInt32 = 0
        var version: (UInt8, UInt8, UInt8, UInt8, UInt16) = (0, 0, 0, 0, 0)
        var limits: (UInt16, UInt16, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0)
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var attributes: (UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0)
        var result: UInt8 = 0
        var status: UInt8 = 0
        var command: UInt8 = 0
        var padding: UInt8 = 0
        var argument: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }
    private enum Command {
        static let read: UInt8 = 5
        static let describe: UInt8 = 9
    }

    private var connection: io_connect_t = 0

    init() {
        guard MemoryLayout<Message>.size == 80 else { return }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        IOServiceOpen(service, mach_task_self_, 0, &connection)
        IOObjectRelease(service)
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    func watts() -> Double? {
        // B0AP is what flows out of (negative) or into the battery, in milliwatts. On battery that is everything
        // the Mac uses. Plugged in it is only the charging power, so there the system total, PSTR, is the answer.
        if let battery = value("B0AP"), battery < 0 { return -battery / 1000 }
        return value("PSTR").flatMap { $0 > 0 && $0 < 500 ? $0 : nil }
    }

    private func value(_ key: String) -> Double? {
        guard connection != 0 else { return nil }
        var request = Message(key: Self.code(key))
        request.command = Command.describe
        guard let description = send(request) else { return nil }

        request.dataSize = description.dataSize
        request.command = Command.read
        guard let answer = send(request) else { return nil }
        switch (description.dataType, description.dataSize) {
        case (Self.code("flt "), 4):
            return Double(Float(bitPattern: UInt32(truncatingIfNeeded: answer.bytes.0)))
        case (Self.code("si32"), 4):
            return Double(Int32(truncatingIfNeeded: answer.bytes.0))
        default:
            return nil
        }
    }

    private func send(_ request: Message) -> Message? {
        var request = request
        var answer = Message()
        var size = MemoryLayout<Message>.size
        let status = IOConnectCallStructMethod(connection, 2, &request, size, &answer, &size)
        return status == KERN_SUCCESS && answer.result == 0 ? answer : nil
    }

    private static func code(_ key: String) -> UInt32 {
        key.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }
}

// MARK: - Temperature

/// The thermometers built into Apple silicon, averaged per part of the chip.
private final class Thermometers {
    private typealias CreateClient = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias SetMatching = @convention(c) (CFTypeRef, CFDictionary) -> Void
    private typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEvent = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias GetFloatValue = @convention(c) (CFTypeRef, UInt32) -> Double

    private static let temperatureEvent: Int64 = 15
    private static let temperatureField: UInt32 = 15 << 16

    private let client: CFTypeRef
    private let copyEvent: CopyEvent
    private let floatValue: GetFloatValue
    private var cpu: [CFTypeRef] = []
    private var gpu: [CFTypeRef] = []
    private var battery: [CFTypeRef] = []

    init?() {
        func symbol<T>(_ name: String, as type: T.Type) -> T? {
            // IOKit is already linked, so this only looks through what is loaded.
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
        }
        guard let createClient = symbol("IOHIDEventSystemClientCreate", as: CreateClient.self),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching", as: SetMatching.self),
              let copyServices = symbol("IOHIDEventSystemClientCopyServices", as: CopyServices.self),
              let copyProperty = symbol("IOHIDServiceClientCopyProperty", as: CopyProperty.self),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent", as: CopyEvent.self),
              let floatValue = symbol("IOHIDEventGetFloatValue", as: GetFloatValue.self),
              let client = createClient(kCFAllocatorDefault)?.takeRetainedValue() else { return nil }
        self.client = client
        self.copyEvent = copyEvent
        self.floatValue = floatValue

        // Temperature sensors only: no keyboard, mouse or any other input device.
        setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        for sensor in copyServices(client)?.takeRetainedValue() as? [CFTypeRef] ?? [] {
            guard let name = (copyProperty(sensor, "Product" as CFString)?.takeRetainedValue() as? String)?.lowercased()
            else { continue }
            if name.contains("battery") {
                battery.append(sensor)
            } else if name.hasPrefix("pmu2 tdie") || name.contains("gpu") {
                gpu.append(sensor)
            } else if name.hasPrefix("pmu tdie") || name.contains("cpu") || name.hasPrefix("eacc") || name.hasPrefix("pacc") {
                cpu.append(sensor)
            }
        }
    }

    func read() -> TemperatureReading {
        TemperatureReading(cpu: average(cpu), gpu: average(gpu), battery: average(battery))
    }

    private func average(_ sensors: [CFTypeRef]) -> Double? {
        let values = sensors.compactMap { sensor -> Double? in
            guard let event = copyEvent(sensor, Self.temperatureEvent, 0, 0)?.takeRetainedValue() else { return nil }
            let value = floatValue(event, Self.temperatureField)
            return value > 5 && value < 125 ? value : nil
        }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
