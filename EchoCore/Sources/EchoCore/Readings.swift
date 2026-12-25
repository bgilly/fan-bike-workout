import Foundation

/// One heart rate reading, stamped with active ride seconds.
public struct HeartSample: Codable, Equatable, Sendable {
    public let t: Double
    public let bpm: Int
    public init(t: Double, bpm: Int) { self.t = t; self.bpm = bpm }
}

public struct RecoveryReading: Equatable, Sendable {
    public let peak: Int
    public let end: Int
    public var drop: Int { peak - end }
}

/// Why a reading was not taken, in words for the summary screen.
public enum NoReading: Error, Equatable, Sendable {
    case notReached, paused, missingHeartRate

    public var text: String {
        switch self {
        case .notReached: return "The ride ended before the reading minute finished."
        case .paused: return "The ride was paused during the reading, so it doesn't count."
        case .missingHeartRate: return "Heart rate was missing for part of the minute."
        }
    }
}

/// The definitions behind every tracked number. Changing one breaks the trend, so each is fixed
/// here, tested, and written in AGENTS.md. Raw samples are kept with each ride so
/// the numbers can be recomputed.
public enum Readings {
    /// A minute counts as covered when heart rate arrived in at least this many of its seconds.
    public static let minimumCoveredSeconds = 45

    /// The 5 minutes at 50 RPM that end the warm-up.
    public static let holdSeconds = 300.0
    /// The heart-rate drop is read over the first minute of the cool-down.
    public static let dropSeconds = 60.0

    /// Fitness: the average heart rate over the last minute of the warm-up, which is the fifth
    /// minute at 50 RPM. Not taken if the ride ended before that minute finished, if the ride was paused
    /// at any time during the hold, or if heart rate covered fewer than 45 of the minute's seconds.
    public static func fitness(program: Program, samples: [HeartSample], pauseMarks: [TimeInterval],
                               riddenSeconds: TimeInterval) -> Result<Double, NoReading> {
        guard let i = program.index(of: .fitness) else { return .failure(.notReached) }
        let end = Double(program.start(ofPhase: i) + program.phases[i].seconds)
        let start = end - holdSeconds
        guard riddenSeconds >= end else { return .failure(.notReached) }
        guard !pauseMarks.contains(where: { $0 >= start && $0 <= end }) else { return .failure(.paused) }
        let window = samples.filter { $0.t >= end - 60 && $0.t < end }
        guard covered(window) >= minimumCoveredSeconds else { return .failure(.missingHeartRate) }
        return .success(Double(window.map(\.bpm).reduce(0, +)) / Double(window.count))
    }

    /// Recovery: peak is the highest heart rate from the start of the last hard interval to the end
    /// of the cool-down's first minute; end is the average over the last 5 seconds of that minute;
    /// the drop is peak minus end. Not taken if the minute did not finish, if the ride was paused
    /// during the last hard interval or the minute, or if heart rate covered fewer than 45 of its seconds.
    public static func recovery(program: Program, samples: [HeartSample], pauseMarks: [TimeInterval],
                                riddenSeconds: TimeInterval) -> Result<RecoveryReading, NoReading> {
        guard let c = program.index(of: .heartRateDrop), let s = program.lastHardIndex else {
            return .failure(.notReached)
        }
        let hardStart = Double(program.start(ofPhase: s))
        let checkStart = Double(program.start(ofPhase: c))
        let checkEnd = checkStart + dropSeconds
        guard riddenSeconds >= checkEnd else { return .failure(.notReached) }
        guard !pauseMarks.contains(where: { $0 >= hardStart && $0 <= checkEnd }) else {
            return .failure(.paused)
        }
        let minute = samples.filter { $0.t >= checkStart && $0.t < checkEnd }
        let last5 = samples.filter { $0.t >= checkEnd - 5 && $0.t < checkEnd }
        let span = samples.filter { $0.t >= hardStart && $0.t < checkEnd }
        guard covered(minute) >= minimumCoveredSeconds, !last5.isEmpty,
              let peak = span.map(\.bpm).max() else {
            return .failure(.missingHeartRate)
        }
        let end = Int((Double(last5.map(\.bpm).reduce(0, +)) / Double(last5.count)).rounded())
        return .success(RecoveryReading(peak: peak, end: end))
    }

    /// Hard seconds: active seconds ridden in hard intervals. Rides that end early keep them.
    public static func hardSeconds(program: Program, riddenSeconds: TimeInterval) -> Int {
        Int(hardWindows(program).map { max(0, min($0.upperBound, riddenSeconds) - $0.lowerBound) }
            .reduce(0, +).rounded(.down))
    }

    /// The highest heart rate in each hard interval that was finished; nil where none arrived.
    public static func hardPeaks(program: Program, samples: [HeartSample], riddenSeconds: TimeInterval) -> [Int?] {
        hardWindows(program).filter { $0.upperBound <= riddenSeconds }.map { w in
            samples.filter { w.contains($0.t) }.map(\.bpm).max()
        }
    }

    /// The RPM to record for a ride. What the person entered wins. If they reached the cool-down and did not
    /// touch the number, it is the one shown to them there: their last result. Otherwise nothing.
    public static func heldRPM(entered: Int?, lastTime: Int?, program: Program, riddenSeconds: TimeInterval) -> Int? {
        if let entered { return entered }
        guard let c = program.phases.firstIndex(where: { $0.kind == .coolDown }),
              riddenSeconds > Double(program.start(ofPhase: c)) else { return nil }
        return lastTime
    }

    /// Rides that end during the warm-up are not kept.
    public static func isKept(program: Program, riddenSeconds: TimeInterval) -> Bool {
        riddenSeconds >= Double(program.phases[0].seconds)
    }

    static func hardWindows(_ program: Program) -> [Range<Double>] {
        program.phases.indices.filter { program.phases[$0].kind == .hard }.map {
            let s = Double(program.start(ofPhase: $0))
            return s..<(s + Double(program.phases[$0].seconds))
        }
    }

    static func covered(_ samples: [HeartSample]) -> Int {
        Set(samples.map { Int($0.t.rounded(.down)) }).count
    }
}

public enum Trend {
    /// Average of each value and up to `window - 1` values before it.
    public static func rollingMean(_ values: [Double], window: Int = 5) -> [Double] {
        values.indices.map { i in
            let slice = values[max(0, i - window + 1)...i]
            return slice.reduce(0, +) / Double(slice.count)
        }
    }
}
