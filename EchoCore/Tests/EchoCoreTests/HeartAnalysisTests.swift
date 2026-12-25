import XCTest
@testable import EchoCore

final class HeartAnalysisTests: XCTestCase {
    func flat(_ from: Int, _ to: Int, _ bpm: Int) -> [HeartSample] { (from..<to).map { HeartSample(t: Double($0), bpm: bpm) } }

    func testZoneEdges() {
        XCTAssertEqual([99, 100, 119, 120, 139, 140, 159, 160, 179, 180, 200, 210].map { Zones.zone(bpm: $0, highest: 200) }, [1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 5])
    }
    func testSecondsAddUpAndZonesMoveWhenTheHighestRises() {
        let h = HeartSummary(samples: flat(9, 110, 100) + flat(110, 210, 150))
        XCTAssertEqual(h.highest, 150)
        XCTAssertEqual(Zones.seconds(h, highest: 150), [0, 100, 0, 0, 100])
        XCTAssertEqual(Zones.seconds(h, highest: 185), [100, 0, 0, 100, 0])
    }
    func testStrayAndEarlyReadingsDoNotSetTheHighest() {
        var s = flat(0, 1, 190) + flat(1, 100, 120)
        s[60] = HeartSample(t: 60, bpm: 220)
        XCTAssertEqual(HeartSummary(samples: s).highest, 120)
        XCTAssertNil(HeartSummary(samples: s).secondsAtBPM[190])
    }
    func testAGapIsNotTimeInAZone() {
        XCTAssertEqual(HeartSummary(samples: flat(9, 20, 100) + flat(200, 210, 100)).secondsAtBPM[100], 20)
        XCTAssertNil(HeartSummary(samples: []).highest)
    }
    func testPhaseHeart() {
        let p = Programs.make(hardIntervals: 1)
        let r = PhaseHeart.all(program: p, samples: flat(0, 480, 100) + flat(480, 720, 150) + flat(720, 800, 140), riddenSeconds: 800)
        XCTAssertEqual(r.map(\.phase.kind), [.warmUp, .hard, .coolDown])
        XCTAssertEqual(r.map(\.average), [100, 150, 140])
        XCTAssertEqual(PhaseHeart.all(program: p, samples: flat(0, 480, 100), riddenSeconds: 480).count, 1)
    }
    func testFirstAndLatestMonth() throws {
        let t0 = Date(timeIntervalSince1970: 0)
        func v(_ d: Double, _ x: Double) -> DatedValue { DatedValue(date: t0.addingTimeInterval(d * 86400), value: x) }
        XCTAssertNil(LongTerm.firstAndLatestMonth([v(0, 110), v(55, 100)]))
        let r = try XCTUnwrap(LongTerm.firstAndLatestMonth([v(0, 112), v(10, 110), v(40, 50), v(80, 101), v(90, 99)]))
        XCTAssertEqual(r.first, 111); XCTAssertEqual(r.latest, 100)
        XCTAssertEqual(LongTerm.runs([v(0, 1), v(10, 1), v(32, 1), v(33, 1)]).map(\.count), [2, 2])
    }
    /// Set ECHO_RIDE to a file of real samples to print what the app would show.
    func testRealRide() throws {
        guard let f = ProcessInfo.processInfo.environment["ECHO_RIDE"] else { throw XCTSkip("no real ride given") }
        let s = try JSONDecoder().decode([HeartSample].self, from: Data(contentsOf: URL(fileURLWithPath: f)))
        let h = HeartSummary(samples: s)
        print("REAL highest", h.highest as Any, "max", s.map(\.bpm).max()!, "total", h.secondsAtBPM.values.reduce(0, +))
        print("REAL zones", Zones.seconds(h, highest: h.highest!).map { $0.rounded() })
        for p in PhaseHeart.all(program: Programs.make(hardIntervals: 1), samples: s, riddenSeconds: 900) { print("REAL", p.phase.kind, p.average, p.highest) }
    }
}
