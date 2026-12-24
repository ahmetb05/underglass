import Foundation

/// How numbers are written everywhere in the app.
enum Format {
    static func percent(_ share: Double) -> String {
        "\(Int((min(1, max(0, share)) * 100).rounded()))%"
    }

    /// For small shares, where whole percents would all read 0 or 1.
    static func finePercent(_ share: Double) -> String {
        "\((share * 100).formatted(.number.precision(.fractionLength(1))))%"
    }

    static func memory(_ bytes: UInt64) -> String {
        scaled(Double(bytes), by: 1024)
    }

    static func storage(_ bytes: Int64) -> String {
        scaled(Double(bytes), by: 1000)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        scaled(bytesPerSecond, by: 1000) + "/s"
    }

    /// Short enough to read at a glance: 939 MB, 1.8 GB, 16 GB, 326 GB. Memory counts in steps of 1024, like Activity
    /// Monitor; disks and networks in steps of 1000, like Finder.
    private static func scaled(_ bytes: Double, by step: Double) -> String {
        var value = bytes / step
        var unit = "KB"
        for larger in ["MB", "GB", "TB"] where value >= 999.5 {
            value /= step
            unit = larger
        }
        let isWhole = value >= 99.5 || unit == "KB" || value == value.rounded()
        return "\(value.formatted(.number.precision(.fractionLength(isWhole ? 0 : 1)))) \(unit)"
    }

    static func temperature(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func watts(_ watts: Double) -> String {
        "\(watts.formatted(.number.precision(.fractionLength(watts < 10 ? 1 : 0)))) W"
    }

    static func duration(minutes: Int) -> String {
        "\(minutes / 60):" + String(format: "%02d", minutes % 60)
    }
}
