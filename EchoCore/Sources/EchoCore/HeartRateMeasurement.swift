import Foundation

/// Decodes the Bluetooth Heart Rate Measurement characteristic (0x2A37). Byte 0 holds flags;
/// bit 0 set means the heart rate is a 16-bit little-endian value, otherwise it is one byte.
public enum HeartRateMeasurement {
    public static func bpm(from bytes: [UInt8]) -> Int? {
        guard let flags = bytes.first else { return nil }
        if flags & 0x01 == 0 {
            guard bytes.count >= 2 else { return nil }
            return Int(bytes[1])
        }
        guard bytes.count >= 3 else { return nil }
        return Int(bytes[1]) | (Int(bytes[2]) << 8)
    }

    public static func bpm(from data: Data) -> Int? { bpm(from: [UInt8](data)) }
}
