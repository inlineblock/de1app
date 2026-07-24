import Foundation
import XCTest
@testable import EurekaScaleLab

final class EurekaProtocolTests: XCTestCase {
    func testKnownPositiveWeightPacket() {
        let data = Data([
            0xAA, 0x09, 0x41,
            0x01,
            0x0A, 0x00,
            0x00,
            0x05, 0x00,
            0x00, 0x51
        ])

        XCTAssertEqual(
            EurekaProtocol.parseStatus(data),
            EurekaStatusPacket(weight: 0.5, timerSeconds: 10, timerRunning: true)
        )
    }

    func testNegativeWeightAndLittleEndianValues() {
        let data = Data([
            0xAA, 0x09, 0x41,
            0x00,
            0x2C, 0x01,
            0x01,
            0x7B, 0x00
        ])

        XCTAssertEqual(
            EurekaProtocol.parseStatus(data),
            EurekaStatusPacket(weight: -12.3, timerSeconds: 300, timerRunning: false)
        )
    }

    func testRejectsShortAndUnknownPackets() {
        XCTAssertNil(EurekaProtocol.parseStatus(Data([0xAA, 0x09, 0x41])))
        XCTAssertNil(
            EurekaProtocol.parseStatus(
                Data([0xAA, 0x09, 0x42, 0, 0, 0, 0, 0, 0])
            )
        )
    }

    func testCommandBytesMatchDe1AppProtocol() {
        XCTAssertEqual(EurekaProtocol.tareCommand, Data([0xAA, 0x02, 0x31, 0x31]))
        XCTAssertEqual(EurekaProtocol.resetTimerCommand, Data([0xAA, 0x02, 0x35, 0x35]))
        XCTAssertEqual(EurekaProtocol.startTimerCommand, Data([0xAA, 0x02, 0x33, 0x33]))
        XCTAssertEqual(EurekaProtocol.stopTimerCommand, Data([0xAA, 0x02, 0x34, 0x34]))
    }
}
