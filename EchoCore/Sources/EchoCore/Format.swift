import Foundation

public enum Format {
    /// 558 -> "9:18"
    public static func minutesSeconds(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}
