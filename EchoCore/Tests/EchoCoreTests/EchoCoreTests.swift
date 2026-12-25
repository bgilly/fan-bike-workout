import XCTest
@testable import EchoCore

private let four = Programs.make(hardIntervals: 4)  // warm-up 0-480, last hard 1740-1980, cool-down 1980-2160

final class ProgramTests: XCTestCase {
    func testLengths() {
        XCTAssertEqual(Programs.all.map(\.name), ["4 hard intervals", "3 hard intervals", "2 hard intervals", "1 hard interval"])
        XCTAssertEqual(Programs.all.map { $0.totalSeconds / 60 }, [36, 29, 22, 15])
        XCTAssertEqual(Programs.all.map { $0.totalSeconds % 60 }, [0, 0, 0, 0])
    }

    func testEveryLengthHasTheSameWarmUpAndCoolDown() {
        for p in Programs.all {
            XCTAssertEqual(p.phases.first, four.phases.first)
            XCTAssertEqual(p.phases.last, four.phases.last)
            XCTAssertEqual(p.lastHardIndex, p.phases.count - 2)
        }
    }

    func testOldProgramsAreNotCurrent() {
        for id in ["optimal", "suboptimal", "minimum"] { XCTAssertFalse(Programs.isCurrent(id: id)) }
        XCTAssertTrue(Programs.isCurrent(id: "hard-4"))
    }
}

/// The sample moments drawn on the approved mockup.
final class MockupMomentTests: XCTestCase {
    func testWarmUpClimbsThenHolds() {
        XCTAssertEqual(four.moment(at: 0).targetRPM, 35)
        XCTAssertEqual(four.moment(at: 90).targetRPM, 43)
        XCTAssertFalse(four.moment(at: 179).isHolding)
        XCTAssertEqual(four.moment(at: 180).targetRPM, 50)
        XCTAssertTrue(four.moment(at: 180).isHolding)
        XCTAssertNil(four.moment(at: 419).fitnessReadingSecondsLeft)
        XCTAssertEqual(four.moment(at: 438).fitnessReadingSecondsLeft, 42)
    }

    func testHard3At23_10() {
        let m = four.moment(at: 1390)
        XCTAssertEqual(m.phase.kind, .hard)
        XCTAssertEqual(m.phase.hardNumber, 3)
        XCTAssertEqual(m.secondsLeftInPhase, 170)
        XCTAssertNil(m.targetRPM)
        XCTAssertEqual(m.next?.kind, .easy)
    }

    func testEasyAt19_20AndCoolDownAt33_20() {
        let e = four.moment(at: 1160)
        XCTAssertEqual(e.phase.kind, .easy); XCTAssertEqual(e.secondsLeftInPhase, 160); XCTAssertEqual(e.targetRPM, 35)
        let c = four.moment(at: 2000)
        XCTAssertEqual(c.phase.kind, .coolDown); XCTAssertEqual(c.secondsLeftInPhase, 160); XCTAssertEqual(c.targetRPM, 35)
    }

    func testTakeoverIsTheLastThreeSeconds() {
        XCTAssertFalse(four.moment(at: 476.9).showsTakeover)
        XCTAssertTrue(four.moment(at: 477).showsTakeover)
        XCTAssertFalse(four.moment(at: 178).showsTakeover, "reaching 50 RPM is not a phase change")
        XCTAssertFalse(four.moment(at: 2159).showsTakeover, "no takeover at the end of the ride")
        XCTAssertTrue(four.moment(at: 2160).isFinished)
    }
}

final class ClockTests: XCTestCase {
    func testPauseStopsTimeAndDatesStayReal() {
        let t0 = Date(timeIntervalSince1970: 1_000)
        var c = RideClock(startedAt: t0)
        c.pause(at: t0.addingTimeInterval(100))
        XCTAssertEqual(c.elapsed(at: t0.addingTimeInterval(400)), 100)
        c.resume(at: t0.addingTimeInterval(400))
        XCTAssertEqual(c.elapsed(at: t0.addingTimeInterval(410)), 110)
        XCTAssertEqual(c.pauseMarks, [100])
        XCTAssertEqual(c.date(atActiveSecond: 99), t0.addingTimeInterval(99))
        XCTAssertEqual(c.date(atActiveSecond: 110), t0.addingTimeInterval(410))
    }
}

final class ReadingTests: XCTestCase {
    func hold(_ bpm: (Int) -> Int) -> [HeartSample] { (180..<480).map { HeartSample(t: Double($0) + 0.4, bpm: bpm($0)) } }

    func testFitnessIsTheLastWarmUpMinute() throws {
        let s = hold { $0 < 420 ? 130 : ($0 % 2 == 0 ? 141 : 143) }
        XCTAssertEqual(try Readings.fitness(program: four, samples: s, pauseMarks: [], riddenSeconds: 2160).get(), 142)
    }

    func testFitnessNotTaken() throws {
        let s = hold { _ in 140 }
        XCTAssertEqual(Readings.fitness(program: four, samples: s, pauseMarks: [300], riddenSeconds: 2160), .failure(.paused))
        XCTAssertEqual(try Readings.fitness(program: four, samples: s, pauseMarks: [100, 700], riddenSeconds: 2160).get(), 140)
        XCTAssertEqual(Readings.fitness(program: four, samples: s, pauseMarks: [], riddenSeconds: 479), .failure(.notReached))
        let gap = s.filter { $0.t < 440 || $0.t > 460 }
        XCTAssertEqual(Readings.fitness(program: four, samples: gap, pauseMarks: [], riddenSeconds: 2160), .failure(.missingHeartRate))
    }

    func testDropUsesOnlyTheFirstCoolDownMinute() throws {
        // 171 just after the last interval, 145 at one minute, 110 by the end of the cool-down.
        let s = (1740..<2160).map { t in
            HeartSample(t: Double(t) + 0.5, bpm: t < 1985 ? min(171, 150 + (t - 1740)) : t < 2040 ? max(145, 171 - (t - 1985)) : 110)
        }
        let r = try Readings.recovery(program: four, samples: s, pauseMarks: [], riddenSeconds: 2160).get()
        XCTAssertEqual([r.peak, r.end, r.drop], [171, 145, 26])
        XCTAssertNoThrow(try Readings.recovery(program: four, samples: s, pauseMarks: [2100], riddenSeconds: 2160).get())
        XCTAssertEqual(Readings.recovery(program: four, samples: s, pauseMarks: [1800], riddenSeconds: 2160), .failure(.paused))
        XCTAssertEqual(Readings.recovery(program: four, samples: s, pauseMarks: [], riddenSeconds: 2039), .failure(.notReached))
    }

    func testHardMinutesCountOnlyHardIntervals() {
        XCTAssertEqual(Programs.all.map { Readings.hardSeconds(program: $0, riddenSeconds: 9999) / 60 }, [16, 12, 8, 4])
        XCTAssertEqual(Readings.hardSeconds(program: four, riddenSeconds: 480), 0)
        XCTAssertEqual(Readings.hardSeconds(program: four, riddenSeconds: 600), 120)
    }

    func testHardPeaks() {
        let s = [HeartSample(t: 500, bpm: 150), HeartSample(t: 700, bpm: 164), HeartSample(t: 800, bpm: 170), HeartSample(t: 1000, bpm: 168)]
        XCTAssertEqual(Readings.hardPeaks(program: four, samples: s, riddenSeconds: 1500), [164, 168])
        XCTAssertEqual(Readings.hardPeaks(program: four, samples: s, riddenSeconds: 2160), [164, 168, nil, nil])
    }

    func testHeldRPM() {
        func held(_ e: Int?, _ l: Int?, _ r: Double) -> Int? { Readings.heldRPM(entered: e, lastTime: l, program: four, riddenSeconds: r) }
        XCTAssertEqual(held(63, 62, 2160), 63)
        XCTAssertEqual(held(nil, 62, 2160), 62, "untouched means the same as last time")
        XCTAssertNil(held(nil, nil, 2160), "a first ride records nothing unless the person taps")
        XCTAssertNil(held(nil, 62, 1500), "ended before the number was shown")
    }

    func testRidesThatEndInTheWarmUpAreNotKept() {
        XCTAssertFalse(Readings.isKept(program: four, riddenSeconds: 479.9))
        XCTAssertTrue(Readings.isKept(program: four, riddenSeconds: 480))
    }

    func testRollingMean() {
        XCTAssertEqual(Trend.rollingMean([10, 20, 30, 40, 50, 60]), [10, 15, 20, 25, 30, 40])
    }
}
