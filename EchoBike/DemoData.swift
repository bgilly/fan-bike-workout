import Foundation
import SwiftData
import EchoCore

/// Sample rides for simulator screenshots. Never used unless launched with `-demo YES`.
enum DemoData {
    /// A plausible heart rate for each second of a ride.
    static func bpm(_ m: RideMoment) -> Int {
        let into = m.secondsIntoPhase
        switch m.phase.kind {
        case .warmUp: return 85 + min(31, Int(31 * into / 420))
        case .hard: return 125 + min(40 + 3 * (m.phase.hardNumber ?? 1), Int(into / 2))
        case .easy, .coolDown: return 171 - Int((27 * (1 - exp(-into / 12))).rounded())
        }
    }

    static func samples(program: Program, upTo elapsed: Double) -> [HeartSample] {
        stride(from: 0.5, to: elapsed, by: 1).map { t in HeartSample(t: t, bpm: bpm(program.moment(at: t))) }
    }

    /// Three rides a week for `-demoDays` days, with 6 weeks off when that is longer than 300.
    static func seed(into context: ModelContext) {
        var rng = SeededRandom(seed: 7)
        let cal = Calendar.current
        let days = LaunchOptions.current.demoDays
        let summaries = Dictionary(uniqueKeysWithValues: Programs.all.map { ($0.id, samples(program: $0, upTo: Double($0.totalSeconds))) })
        for ago in stride(from: days, through: 0, by: -1) {
            guard let day = cal.date(byAdding: .day, value: -ago, to: cal.startOfDay(for: Date())),
                  [3, 5, 7].contains(cal.component(.weekday, from: day)), !(days > 300 && (120...162).contains(ago)) else { continue }
            let gained = 1 - exp(-Double(days - ago) / 90)
            let program = rng.next() > 0.7 ? Programs.all[2] : Programs.all[3]
            let total = Double(program.totalSeconds)
            let ride = Ride(startedAt: cal.date(bySettingHour: 7, minute: 0, second: 0, of: day) ?? day, programID: program.id,
                            programName: program.name, plannedSeconds: program.totalSeconds, riddenSeconds: total,
                            hardSeconds: Readings.hardSeconds(program: program, riddenSeconds: total),
                            fitnessBPM: (113 - 14 * gained + (rng.next() - 0.5) * 6).rounded(), recoveryPeak: 170,
                            recoveryEnd: 158 - Int(8 * gained), heldRPM: Int((65 + 8 * gained + (rng.next() - 0.5) * 3).rounded()) - (program.id == "hard-2" ? 3 : 0),
                            samples: summaries[program.id] ?? [], pauseMarks: [])
            context.insert(ride)
        }
        if let marker = cal.date(byAdding: .day, value: -days / 2, to: Date()), days > 30 { context.insert(ChangeMarker(date: marker, note: "had the flu")) }
        try? context.save()
    }
}

struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    /// A number from 0 up to 1.
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}
