import Foundation

/// Seconds spent at each heart rate in one ride. Small enough to keep for every ride, so zones can
/// be worked out again for all of them when the highest heart rate rises.
public struct HeartSummary: Codable, Equatable, Sendable {
    public var secondsAtBPM: [Int: Double]
    /// The highest heart rate held for 5 seconds. One stray reading does not count.
    public var highest: Int?

    static let heldSeconds = 5.0

    public init(samples: [HeartSample]) {
        let s = Self.usable(samples)
        var seconds: [Int: Double] = [:]
        for (i, x) in s.enumerated() {
            // A gap in the signal is not counted as time in a zone.
            let next = i + 1 < s.count ? s[i + 1].t - x.t : 1
            seconds[x.bpm, default: 0] += next <= 3 ? max(0, next) : 1
        }
        secondsAtBPM = seconds
        var best: Int?
        var j = 0
        for i in s.indices {
            if j < i { j = i }
            while j < s.count, s[j].t - s[i].t < Self.heldSeconds { j += 1 }
            guard j < s.count, s[j].t - s[i].t <= Self.heldSeconds + 3 else { continue }
            if let low = s[i...j].map(\.bpm).min() { best = max(best ?? 0, low) }
        }
        highest = best
    }

    /// All but the first reading, which can be an old value from the watch.
    public static func usable(_ samples: [HeartSample]) -> [HeartSample] { Array(samples.dropFirst()) }
}

/// Five zones, as shares of the highest heart rate recorded.
public enum Zones {
    public static let names = ["1 · under 60%", "2 · 60–70%", "3 · 70–80%", "4 · 80–90%", "5 · 90%+"]

    /// 1 to 5.
    public static func zone(bpm: Int, highest: Int) -> Int {
        let percent = bpm * 100
        if percent >= 90 * highest { return 5 }
        if percent >= 80 * highest { return 4 }
        if percent >= 70 * highest { return 3 }
        if percent >= 60 * highest { return 2 }
        return 1
    }

    /// Seconds in zones 1 to 5.
    public static func seconds(_ summary: HeartSummary, highest: Int) -> [Double] {
        var z = [Double](repeating: 0, count: 5)
        for (bpm, s) in summary.secondsAtBPM { z[zone(bpm: bpm, highest: highest) - 1] += s }
        return z
    }
}

/// Heart rate within one phase of a ride.
public struct PhaseHeart: Equatable, Sendable {
    public let phase: Phase
    public let average: Int
    public let highest: Int

    public static func all(program: Program, samples: [HeartSample], riddenSeconds: Double) -> [PhaseHeart] {
        let s = HeartSummary.usable(samples)
        return program.phases.indices.compactMap { i in
            let start = Double(program.start(ofPhase: i)), end = min(start + Double(program.phases[i].seconds), riddenSeconds)
            let b = s.filter { $0.t >= start && $0.t < end }.map(\.bpm)
            guard let top = b.max() else { return nil }
            return PhaseHeart(phase: program.phases[i], average: Int((Double(b.reduce(0, +)) / Double(b.count)).rounded()), highest: top)
        }
    }
}

public struct DatedValue: Equatable, Sendable {
    public let date: Date
    public let value: Double
    public init(date: Date, value: Double) { self.date = date; self.value = value }
}

public enum LongTerm {
    static let month = 28.0 * 86400

    /// The average of the first 4 weeks and of the 4 weeks up to the latest reading. Nil until the
    /// readings span 8 weeks, so the two never overlap.
    public static func firstAndLatestMonth(_ v: [DatedValue]) -> (first: Double, latest: Double)? {
        let v = v.sorted { $0.date < $1.date }
        guard let a = v.first?.date, let z = v.last?.date, z.timeIntervalSince(a) >= 2 * month else { return nil }
        func mean(_ x: [DatedValue]) -> Double { x.map(\.value).reduce(0, +) / Double(x.count) }
        return (mean(v.filter { $0.date.timeIntervalSince(a) < month }), mean(v.filter { z.timeIntervalSince($0.date) < month }))
    }

    /// Splits readings where the person stopped for more than 3 weeks, so a line is not drawn across the gap.
    public static func runs(_ v: [DatedValue]) -> [[DatedValue]] {
        var out: [[DatedValue]] = []
        for x in v.sorted(by: { $0.date < $1.date }) {
            if let last = out.last?.last, x.date.timeIntervalSince(last.date) <= 21 * 86400 { out[out.count - 1].append(x) } else { out.append([x]) }
        }
        return out
    }
}
