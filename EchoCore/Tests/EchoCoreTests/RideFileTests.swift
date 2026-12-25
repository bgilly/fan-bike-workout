import XCTest
@testable import EchoCore

final class RideFileTests: XCTestCase {
    func ride() -> RideFile {
        RideFile(startedAt: Date(timeIntervalSince1970: 1_800_000_000.73), programID: "hard-1", programName: "1 hard interval",
                 plannedSeconds: 900, riddenSeconds: 900, hardSeconds: 240, fitnessBPM: 110.4, recoveryPeak: 160,
                 recoveryEnd: 140, heldRPM: 60, pauseMarks: [70.25], samples: [HeartSample(t: 0.51, bpm: 90), HeartSample(t: 1.5, bpm: 91)])
    }
    func testRoundTripKeepsEverything() throws {
        XCTAssertEqual(try RideFile.decode(ride().encoded()), ride())
    }
    func testMissingReadingsSurvive() throws {
        var r = ride(); r.heldRPM = nil; r.fitnessBPM = nil; r.recoveryPeak = nil; r.recoveryEnd = nil
        XCTAssertEqual(try RideFile.decode(r.encoded()), r)
    }
    func testSameRideAlwaysHasTheSameNameAndBytes() throws {
        let again = try RideFile.decode(ride().encoded())
        XCTAssertEqual(again.fileName, ride().fileName)
        XCTAssertEqual(try again.encoded(), try ride().encoded())
    }
    func testDamagedFileIsRefused() { XCTAssertThrowsError(try RideFile.decode(Data("{\"format\":1".utf8))) }
}
