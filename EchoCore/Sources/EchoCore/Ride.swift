import Foundation

/// Active ride time, from timestamps rather than ticks, so it stays right when the app is in the
/// background. Pauses stop it. `pauseMarks` are the active seconds at which each pause began.
public struct RideClock: Equatable, Sendable {
    public let startedAt: Date
    public private(set) var pausedSeconds: TimeInterval = 0
    public private(set) var pausedAt: Date?
    public private(set) var pauseMarks: [TimeInterval] = []

    /// How long each pause lasted, in the order of `pauseMarks`. An unfinished pause has no entry.
    public private(set) var pauseLengths: [TimeInterval] = []

    public init(startedAt: Date) { self.startedAt = startedAt }

    /// The real time at which active second `t` was ridden, for apps that need dates.
    public func date(atActiveSecond t: TimeInterval) -> Date {
        let paused = zip(pauseMarks, pauseLengths).filter { $0.0 < t }.map(\.1).reduce(0, +)
        return startedAt.addingTimeInterval(t + paused)
    }

    public var isPaused: Bool { pausedAt != nil }

    public func elapsed(at now: Date) -> TimeInterval {
        let end = pausedAt ?? now
        return max(0, end.timeIntervalSince(startedAt) - pausedSeconds)
    }

    public mutating func pause(at now: Date) {
        guard pausedAt == nil else { return }
        pauseMarks.append(elapsed(at: now))
        pausedAt = now
    }

    public mutating func resume(at now: Date) {
        guard let p = pausedAt else { return }
        let length = max(0, now.timeIntervalSince(p))
        pausedSeconds += length
        pauseLengths.append(length)
        pausedAt = nil
    }
}

/// Where a ride is at a given number of active seconds.
public struct RideMoment: Equatable, Sendable {
    public let program: Program
    public let elapsed: TimeInterval
    public let phaseIndex: Int
    public let secondsIntoPhase: TimeInterval
    public let isFinished: Bool

    public var phase: Phase { program.phases[phaseIndex] }
    public var next: Phase? {
        phaseIndex + 1 < program.phases.count ? program.phases[phaseIndex + 1] : nil
    }

    public var secondsLeftInPhase: Int {
        if isFinished { return 0 }
        return Int((Double(phase.seconds) - secondsIntoPhase).rounded(.up))
    }

    /// The last 3 seconds before a phase change fill the screen with the next phase.
    public var showsTakeover: Bool { !isFinished && next != nil && secondsLeftInPhase <= 3 }

    public var fractionDone: Double { min(1, elapsed / Double(program.totalSeconds)) }

    public var elapsedWholeSeconds: Int { Int(elapsed.rounded(.down)) }

    /// The RPM to hold right now, rounded to the nearest one. Nil in a hard interval.
    public var targetRPM: Int? {
        switch phase.target {
        case let .rampThenHold(from, to, rampSeconds):
            let f = min(1, max(0, secondsIntoPhase / Double(rampSeconds)))
            return Int((Double(from) + Double(to - from) * f).rounded())
        case let .exact(v): return v
        case .bestEffort: return nil
        }
    }

    /// True once the warm-up has reached the RPM it stays at.
    public var isHolding: Bool {
        guard case let .rampThenHold(_, _, rampSeconds) = phase.target else { return false }
        return secondsIntoPhase >= Double(rampSeconds)
    }

    /// Seconds left in the fitness reading, during the minute it is taken.
    public var fitnessReadingSecondsLeft: Int? {
        guard phase.role == .fitness, !isFinished, secondsLeftInPhase <= 60 else { return nil }
        return secondsLeftInPhase
    }
}

extension Program {
    public func moment(at elapsed: TimeInterval) -> RideMoment {
        let total = Double(totalSeconds)
        if elapsed >= total {
            let last = phases.count - 1
            return RideMoment(program: self, elapsed: total, phaseIndex: last,
                              secondsIntoPhase: Double(phases[last].seconds), isFinished: true)
        }
        var start = 0.0
        for (i, p) in phases.enumerated() {
            let end = start + Double(p.seconds)
            if elapsed < end {
                return RideMoment(program: self, elapsed: max(0, elapsed), phaseIndex: i,
                                  secondsIntoPhase: max(0, elapsed - start), isFinished: false)
            }
            start = end
        }
        fatalError("unreachable")
    }
}
