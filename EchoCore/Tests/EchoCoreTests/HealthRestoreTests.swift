import XCTest
@testable import EchoCore

final class HealthRestoreTests: XCTestCase {
    func testARideWithPausesComesBackFromDatesAlone() throws {
        let p = Programs.make(hardIntervals: 1), t0 = Date(timeIntervalSince1970: 1_800_000_000.73)
        var clock = RideClock(startedAt: t0)
        clock.pause(at: t0.addingTimeInterval(500)); clock.resume(at: t0.addingTimeInterval(560))
        clock.pause(at: t0.addingTimeInterval(660)); clock.resume(at: t0.addingTimeInterval(670))
        let samples = (0..<900).map { HeartSample(t: Double($0) + 0.5, bpm: $0 < 480 ? 110 : $0 < 720 ? 120 + ($0 - 480) / 5 : max(130, 168 - ($0 - 720) / 2)) }
        let full = RideFile(startedAt: t0, programID: p.id, programName: p.name, plannedSeconds: 900, riddenSeconds: 900, hardSeconds: 240,
                            fitnessBPM: try Readings.fitness(program: p, samples: samples, pauseMarks: clock.pauseMarks, riddenSeconds: 900).get(),
                            recoveryPeak: nil, recoveryEnd: nil, heldRPM: 65, pauseMarks: clock.pauseMarks, pauseLengths: clock.pauseLengths, samples: samples)
        let cloud = try RideFile.decode(full.withoutHeartRate.encoded())
        XCTAssertTrue(cloud.samples.isEmpty); XCTAssertNil(cloud.fitnessBPM); XCTAssertEqual(cloud.heldRPM, 65)
        let text = String(decoding: try cloud.encoded(), as: UTF8.self)
        XCTAssertFalse(text.contains("bpm") || text.contains("fitnessBPM") || text.contains("recovery"))
        let back = cloud.restored(with: samples.map { (clock.date(atActiveSecond: $0.t), $0.bpm) })
        XCTAssertEqual(back.samples.map(\.bpm), samples.map(\.bpm))
        for (a, b) in zip(back.samples, samples) { XCTAssertEqual(a.t, b.t, accuracy: 0.01) }
        XCTAssertEqual(back.fitnessBPM, full.fitnessBPM)
    }
    func testReadingsTakenDuringAPauseAreDropped() {
        let t = RideTimeline(start: Date(timeIntervalSince1970: 0), pauseMarks: [100], pauseLengths: [60])
        let s = t.samples([99, 130, 161].map { (Date(timeIntervalSince1970: $0), 100) }, riddenSeconds: 900)
        XCTAssertEqual(s.map(\.t), [99, 101])
    }
}
