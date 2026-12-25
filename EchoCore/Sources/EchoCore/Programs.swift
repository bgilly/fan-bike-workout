import Foundation

/// The kind of riding a phase asks for. Each kind has its own screen color.
public enum PhaseKind: String, Codable, Sendable {
    case warmUp, hard, easy, coolDown
}

/// The RPM a phase asks for. No phase asks for a range.
public enum Target: Equatable, Sendable {
    /// Climbs from one RPM to another over the first `rampSeconds`, then stays there.
    case rampThenHold(from: Int, to: Int, rampSeconds: Int)
    case exact(Int)
    /// No number: the fastest pace the person can hold to the end of the phase.
    case bestEffort
}

/// What the app reads during a phase, if anything.
public enum PhaseRole: Equatable, Sendable {
    case none
    /// The warm-up. Heart rate is read in its last minute, at 50 RPM.
    case fitness
    /// The cool-down. The heart-rate drop is read over its first minute.
    case heartRateDrop
}

public struct Phase: Equatable, Sendable {
    public let kind: PhaseKind
    public let seconds: Int
    public let target: Target
    public let role: PhaseRole
    public let hardNumber: Int?
    public let hardCount: Int?

    public init(kind: PhaseKind, seconds: Int, target: Target, role: PhaseRole = .none,
                hardNumber: Int? = nil, hardCount: Int? = nil) {
        self.kind = kind
        self.seconds = seconds
        self.target = target
        self.role = role
        self.hardNumber = hardNumber
        self.hardCount = hardCount
    }
}

public struct Program: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let phases: [Phase]

    public var totalSeconds: Int { phases.reduce(0) { $0 + $1.seconds } }

    /// Seconds from the start of the ride to the start of phase `index`.
    public func start(ofPhase index: Int) -> Int {
        phases.prefix(index).reduce(0) { $0 + $1.seconds }
    }

    public func index(of role: PhaseRole) -> Int? {
        phases.firstIndex { $0.role == role }
    }

    public var lastHardIndex: Int? {
        phases.lastIndex { $0.kind == .hard }
    }
}

/// One workout in four lengths: an 8-minute warm-up (35 rising to
/// 50 RPM over 3 minutes, then 5 minutes at 50), 1 to 4 hard intervals of 4 minutes at the fastest
/// pace the person can hold, 3 easy minutes at 35 RPM between them, and a 3-minute cool-down at 35 RPM.
public enum Programs {
    /// The pace held at the end of every warm-up. 50 unless the person chose another in setup.
    nonisolated(unsafe) public static var steadyRPM = 50
    public static let steadyChoices = Array(stride(from: 30, through: 70, by: 5))
    /// Easy riding is this much slower than the steady pace.
    public static var easyRPM: Int { steadyRPM - 15 }
    /// Where someone with no result yet should start a hard interval.
    public static var firstHardRPM: Int { steadyRPM + 5 }

    public static var all: [Program] { [4, 3, 2, 1].map(make) }

    public static func program(id: String) -> Program? { all.first { $0.id == id } }

    /// Rides from before 2026-12-21 used other programs, so their readings are not comparable.
    public static func isCurrent(id: String) -> Bool { program(id: id) != nil }

    public static func make(hardIntervals n: Int) -> Program {
        var p = [Phase(kind: .warmUp, seconds: 480,
                       target: .rampThenHold(from: easyRPM, to: steadyRPM, rampSeconds: 180), role: .fitness)]
        for i in 1...n {
            p.append(Phase(kind: .hard, seconds: 240, target: .bestEffort, hardNumber: i, hardCount: n))
            if i < n { p.append(Phase(kind: .easy, seconds: 180, target: .exact(easyRPM))) }
        }
        p.append(Phase(kind: .coolDown, seconds: 180, target: .exact(easyRPM), role: .heartRateDrop))
        return Program(id: "hard-\(n)", name: n == 1 ? "1 hard interval" : "\(n) hard intervals", phases: p)
    }
}
