import XCTest
@testable import EchoCore

final class PublicVersionTests: XCTestCase {
    override func tearDown() { Programs.steadyRPM = 50 }
    func testPacesFollowTheSteadyPace() {
        Programs.steadyRPM = 40
        let p = Programs.make(hardIntervals: 2)
        XCTAssertEqual(p.moment(at: 0).targetRPM, 25)
        XCTAssertEqual(p.moment(at: 400).targetRPM, 40)
        XCTAssertEqual(p.phases.filter { $0.kind == .easy || $0.kind == .coolDown }.map(\.target), [.exact(25), .exact(25)])
        XCTAssertEqual(Programs.firstHardRPM, 45)
        XCTAssertEqual(p.totalSeconds, 22 * 60, "the pace never changes the times")
    }
    func testBackupKeepsHeartRate() throws {
        let r = RideFile(startedAt: Date(timeIntervalSince1970: 1_800_000_000), programID: "hard-1", programName: "1 hard interval", plannedSeconds: 900,
                         riddenSeconds: 900, hardSeconds: 240, fitnessBPM: 110, recoveryPeak: 160, recoveryEnd: 140, heldRPM: 60, steadyRPM: 45,
                         pauseMarks: [], samples: [HeartSample(t: 1, bpm: 99)])
        let b = BackupFile(rides: [r], notes: [NoteFile(date: Date(timeIntervalSince1970: 5), note: "flu")])
        XCTAssertEqual(try BackupFile.decode(b.encoded()), b)
        XCTAssertEqual(r.withoutHeartRate.hadHeartRate, true)
    }
    func testOlderFilesStillOpen() throws {
        let old = #"{"format":1,"hardSeconds":240,"pauseMarks":[],"plannedSeconds":900,"programID":"hard-1","programName":"x","riddenSeconds":900,"samples":[{"bpm":99,"t":1}],"startedAt":"2026-01-01T12:00:00Z"}"#
        let r = try RideFile.decode(Data(old.utf8))
        XCTAssertNil(r.steadyRPM); XCTAssertNil(r.hadHeartRate); XCTAssertEqual(r.samples.count, 1)
    }
}
