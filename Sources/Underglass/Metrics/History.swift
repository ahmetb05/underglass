import Foundation

/// The last few minutes of one value.
struct History: Sendable, Equatable {
    struct Sample: Sendable, Equatable {
        let time: TimeInterval
        let value: Double
    }

    static let span: TimeInterval = 180

    private(set) var samples: [Sample] = []

    var peak: Double { samples.lazy.map(\.value).max() ?? 0 }

    /// The span cut into `count` equal parts, oldest first, with the highest value in each; nil where nothing was
    /// measured. A sample stands for the time since the one before it, unless that was so long ago that the Mac slept.
    func peaks(count: Int) -> [Double?] {
        var peaks = [Double?](repeating: nil, count: count)
        guard let now = samples.last?.time else { return peaks }
        let part = Self.span / Double(count)
        var previous = -TimeInterval.infinity
        for sample in samples {
            let from = Int(((max(previous, sample.time - 20) - now) / part).rounded(.down)) + count
            let to = Int(((sample.time - now) / part).rounded(.up)) + count - 1
            for index in max(0, from)..<max(0, from, min(count, to + 1)) {
                peaks[index] = max(peaks[index] ?? 0, sample.value)
            }
            previous = sample.time
        }
        return peaks
    }

    mutating func append(_ value: Double, at time: TimeInterval) {
        samples.append(Sample(time: time, value: value))
        // One sample older than the span stays, so the line runs off the edge instead of starting short of it.
        while samples.count > 2, samples[1].time < time - Self.span { samples.removeFirst() }
    }
}
