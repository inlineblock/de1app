import Foundation

struct EurekaStatusPacket: Equatable {
    let weight: Double
    let timerSeconds: Int
    let timerRunning: Bool
}

enum EurekaProtocol {
    static let tareCommand = Data([0xAA, 0x02, 0x31, 0x31])
    static let powerOffCommand = Data([0xAA, 0x02, 0x32, 0x32])
    static let startTimerCommand = Data([0xAA, 0x02, 0x33, 0x33])
    static let stopTimerCommand = Data([0xAA, 0x02, 0x34, 0x34])
    static let resetTimerCommand = Data([0xAA, 0x02, 0x35, 0x35])

    static func parseStatus(_ data: Data) -> EurekaStatusPacket? {
        let bytes = [UInt8](data)
        guard bytes.count >= 9 else { return nil }
        guard bytes[0] == 0xAA, bytes[1] == 0x09, bytes[2] == 0x41 else { return nil }

        let timerSeconds = Int(UInt16(bytes[4]) | (UInt16(bytes[5]) << 8))
        let magnitude = Double(UInt16(bytes[7]) | (UInt16(bytes[8]) << 8)) / 10.0
        let weight = bytes[6] == 1 ? -magnitude : magnitude

        return EurekaStatusPacket(
            weight: weight,
            timerSeconds: timerSeconds,
            timerRunning: bytes[3] != 0
        )
    }
}
