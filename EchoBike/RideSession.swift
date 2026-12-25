import Foundation
import Combine
import UIKit
import EchoCore

struct RideResult {
    let program: Program
    let ride: Ride
    let fitness: Result<Double, NoReading>
    let recovery: Result<RecoveryReading, NoReading>
    let hardPeaks: [Int?]
    let lastTime: Int?
    let saved: Bool
    let forHealth: FinishedRide?
}

/// One ride from the start countdown to the summary. Time comes from timestamps, so it stays right
/// while the app is in the background (for example while the person changes a podcast).
@MainActor
final class RideSession: ObservableObject {
    enum Stage: Equatable { case countdown, riding, finished }

    let program: Program
    /// The RPM held on the last ride of this length, if there is one.
    let lastTime: Int?
    /// What the number starts at in the cool-down when there is no last ride.
    static var firstRideRPM: Int { Programs.firstHardRPM }
    /// The highest heart rate on any earlier ride, for the live zone.
    let highestBefore: Int?
    @Published private(set) var enteredRPM: Int?
    @Published private(set) var stage: Stage
    @Published private(set) var now = Date()
    @Published var forcePaused = false

    private(set) var clock: RideClock?
    private(set) var samples: [HeartSample] = []
    private let countdownEnds: Date
    private let skipTo: Double  // simulator checks only: start this many seconds into the ride
    private let frozenElapsed: Double?
    private let frozenCountdown: Int?
    private var cancellables: Set<AnyCancellable> = []
    var onFinish: ((RideSession) -> Void)?

    init(program: Program, heartRate: HeartRateHub, lastTime: Int?, highestBefore: Int?, countdownSeconds: Double = 10, skipTo: Double = 0,
         frozenElapsed: Double? = nil, frozenCountdown: Int? = nil, prefill: [HeartSample] = []) {
        self.program = program
        self.lastTime = lastTime
        self.highestBefore = highestBefore
        self.skipTo = skipTo
        self.frozenElapsed = frozenElapsed
        self.frozenCountdown = frozenCountdown
        self.countdownEnds = Date().addingTimeInterval(countdownSeconds)
        self.stage = frozenElapsed == nil ? .countdown : .riding
        self.samples = prefill
        UIApplication.shared.isIdleTimerDisabled = true
        Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()
            .sink { [weak self] t in self?.tick(t) }
            .store(in: &cancellables)
        heartRate.$latest.compactMap { $0 }
            .sink { [weak self] v in self?.record(v) }
            .store(in: &cancellables)
    }

    var countdownLeft: Int {
        frozenCountdown ?? max(1, Int(countdownEnds.timeIntervalSince(now).rounded(.up)))
    }

    var elapsed: Double { frozenElapsed ?? clock?.elapsed(at: now) ?? 0 }
    var riddenSeconds: Double { min(elapsed, Double(program.totalSeconds)) }
    var moment: RideMoment { program.moment(at: elapsed) }
    var isPaused: Bool { forcePaused || (clock?.isPaused ?? false) }
    var isFrozen: Bool { frozenElapsed != nil || frozenCountdown != nil }

    var shownRPM: Int { enteredRPM ?? lastTime ?? Self.firstRideRPM }
    func changeRPM(by d: Int) { enteredRPM = min(120, max(30, shownRPM + d)) }

    func pause() { clock?.pause(at: Date()); now = Date() }
    func resume() { forcePaused = false; clock?.resume(at: Date()); now = Date() }
    func end() { finish() }

    private func tick(_ t: Date) {
        guard !isFrozen else { return }
        now = t
        switch stage {
        case .countdown:
            if t >= countdownEnds {
                clock = RideClock(startedAt: countdownEnds.addingTimeInterval(-skipTo))
                stage = .riding
            }
        case .riding:
            if elapsed >= Double(program.totalSeconds) { finish() }
        case .finished:
            break
        }
    }

    private func record(_ v: HeartRateValue) {
        guard !isFrozen, stage == .riding, let c = clock, !c.isPaused else { return }
        samples.append(HeartSample(t: c.elapsed(at: v.at), bpm: v.bpm))
    }

    private func finish() {
        guard stage != .finished else { return }
        stage = .finished
        cancellables.removeAll()
        UIApplication.shared.isIdleTimerDisabled = false
        onFinish?(self)
    }

    func result() -> RideResult {
        let ridden = riddenSeconds
        let marks = clock?.pauseMarks ?? []
        let fitness = Readings.fitness(program: program, samples: samples, pauseMarks: marks, riddenSeconds: ridden)
        let recovery = Readings.recovery(program: program, samples: samples, pauseMarks: marks, riddenSeconds: ridden)
        let ride = Ride(startedAt: clock?.startedAt ?? Date(), programID: program.id, programName: program.name,
                        plannedSeconds: program.totalSeconds, riddenSeconds: ridden,
                        hardSeconds: Readings.hardSeconds(program: program, riddenSeconds: ridden),
                        fitnessBPM: try? fitness.get(), recoveryPeak: (try? recovery.get())?.peak,
                        recoveryEnd: (try? recovery.get())?.end,
                        heldRPM: Readings.heldRPM(entered: enteredRPM, lastTime: lastTime, program: program, riddenSeconds: ridden),
                        steadyRPM: Programs.steadyRPM, samples: samples, pauseMarks: marks, pauseLengths: clock?.pauseLengths)
        return RideResult(program: program, ride: ride, fitness: fitness, recovery: recovery,
                          hardPeaks: Readings.hardPeaks(program: program, samples: samples, riddenSeconds: ridden),
                          lastTime: lastTime, saved: Readings.isKept(program: program, riddenSeconds: ridden),
                          forHealth: clock.map { FinishedRide(clock: $0, samples: samples, riddenSeconds: ridden) })
    }
}
