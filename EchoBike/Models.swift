import Foundation
import SwiftData
import EchoCore

/// One ride. Raw heart rate samples and pause marks are kept so the readings can be recomputed
/// if a definition ever changes.
@Model
final class Ride {
    var startedAt: Date
    var programID: String
    var programName: String
    var plannedSeconds: Int
    var riddenSeconds: Double
    var hardSeconds: Int
    var fitnessBPM: Double?
    var recoveryPeak: Int?
    var recoveryEnd: Int?
    /// The RPM the person held for most of the hard minutes. Nil when not recorded, and on rides before 2026-12-21.
    var heldRPM: Int?
    var steadyRPM: Int?
    var hadHeartRate: Bool?
    /// True once its heart rate is known to be in Apple Health.
    var inHealth: Bool?
    /// Worked out from the samples and kept, so long-term screens do not read every sample of every ride.
    var heartSummaryJSON: Data?
    var samplesJSON: Data
    var pauseMarksJSON: Data
    var pauseLengthsJSON: Data?

    init(startedAt: Date, programID: String, programName: String, plannedSeconds: Int,
         riddenSeconds: Double, hardSeconds: Int, fitnessBPM: Double?, recoveryPeak: Int?,
         recoveryEnd: Int?, heldRPM: Int?, steadyRPM: Int? = nil, hadHeartRate: Bool? = nil, samples: [HeartSample], pauseMarks: [TimeInterval], pauseLengths: [TimeInterval]? = nil) {
        self.startedAt = startedAt
        self.programID = programID
        self.programName = programName
        self.plannedSeconds = plannedSeconds
        self.riddenSeconds = riddenSeconds
        self.hardSeconds = hardSeconds
        self.fitnessBPM = fitnessBPM
        self.recoveryPeak = recoveryPeak
        self.recoveryEnd = recoveryEnd
        self.heldRPM = heldRPM
        self.steadyRPM = steadyRPM
        self.hadHeartRate = hadHeartRate ?? !samples.isEmpty
        self.pauseLengthsJSON = pauseLengths.flatMap { try? JSONEncoder().encode($0) }
        self.heartSummaryJSON = samples.isEmpty ? nil : try? JSONEncoder().encode(HeartSummary(samples: samples))
        self.samplesJSON = (try? JSONEncoder().encode(samples)) ?? Data()
        self.pauseMarksJSON = (try? JSONEncoder().encode(pauseMarks)) ?? Data()
    }

    var samples: [HeartSample] { (try? JSONDecoder().decode([HeartSample].self, from: samplesJSON)) ?? [] }
    var heartSummary: HeartSummary? { heartSummaryJSON.flatMap { try? JSONDecoder().decode(HeartSummary.self, from: $0) } }

    /// Puts back what was missing after a new phone brought the ride from iCloud without heart rate.
    func take(_ f: RideFile) {
        samplesJSON = (try? JSONEncoder().encode(f.samples)) ?? Data()
        fitnessBPM = f.fitnessBPM; recoveryPeak = f.recoveryPeak; recoveryEnd = f.recoveryEnd
        heartSummaryJSON = nil
        addMissingSummary()
    }

    /// Rides saved before version 3 have no summary yet.
    func addMissingSummary() {
        guard heartSummaryJSON == nil else { return }
        let s = samples
        if !s.isEmpty { heartSummaryJSON = try? JSONEncoder().encode(HeartSummary(samples: s)) }
    }

    /// Readings from the old programs came after a different warm-up and are not comparable.
    var isCurrentProgram: Bool { Programs.isCurrent(id: programID) }

    /// Fitness readings compare only at the same steady pace.
    var isAtSteadyPace: Bool { isCurrentProgram && (steadyRPM ?? 50) == Programs.steadyRPM }
    var isMissingHeartRate: Bool { hadHeartRate == true && samplesJSON.count < 5 }

    var recoveryDrop: Int? {
        guard let p = recoveryPeak, let e = recoveryEnd else { return nil }
        return p - e
    }
}

/// A dated note, such as an illness, drawn as a dashed line on the progress charts.
@Model
final class ChangeMarker {
    var date: Date
    var note: String
    init(date: Date, note: String) { self.date = date; self.note = note }
}

enum Week {
    static func interval(containing date: Date) -> DateInterval {
        Calendar.current.dateInterval(of: .weekOfYear, for: date) ?? DateInterval(start: date, duration: 7 * 86400)
    }

    static func rides(_ rides: [Ride], inWeekOf date: Date) -> [Ride] {
        let w = interval(containing: date)
        return rides.filter { w.contains($0.startedAt) }
    }

    /// Rides on the old programs counted steady riding as hard, so they are left out.
    static func hardMinutes(_ rides: [Ride]) -> Int { rides.filter(\.isCurrentProgram).map(\.hardSeconds).reduce(0, +) / 60 }
}

extension [Ride] {
    /// The highest recorded heart rate, on any ride. Zones are shares of it.
    var highestBPM: Int? { compactMap { $0.heartSummary?.highest }.max() }

    /// The RPM recorded on the latest ride of the same length.
    func lastHeldRPM(programID: String) -> Int? {
        filter { $0.programID == programID && $0.heldRPM != nil }.max { $0.startedAt < $1.startedAt }?.heldRPM
    }
}
