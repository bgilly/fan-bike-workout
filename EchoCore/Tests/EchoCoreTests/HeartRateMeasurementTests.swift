import XCTest
@testable import EchoCore

final class HeartRateMeasurementTests: XCTestCase {
    func testOneByteValue() { XCTAssertEqual(HeartRateMeasurement.bpm(from: [0x00, 72]), 72) }
    func testTwoByteValue() { XCTAssertEqual(HeartRateMeasurement.bpm(from: [0x01, 0x2C, 0x01]), 300) }
    func testOtherFlagsIgnored() { XCTAssertEqual(HeartRateMeasurement.bpm(from: [0x16, 80, 0x10, 0x03]), 80) }
    func testTooShort() {
        XCTAssertNil(HeartRateMeasurement.bpm(from: []))
        XCTAssertNil(HeartRateMeasurement.bpm(from: [0x00]))
        XCTAssertNil(HeartRateMeasurement.bpm(from: [0x01, 0x2C]))
    }
}
