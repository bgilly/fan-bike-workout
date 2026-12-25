import SwiftUI
import EchoCore

/// Colors and type: each part of the workout has its own color.
enum Theme {
    static let warmUp = Color(hex: 0xA15C07)
    static let hard = Color(hex: 0xD6361F)
    static let easy = Color(hex: 0x4E6E82)
    static let background = Color(hex: 0x101418)
    static let card = Color(hex: 0x1A2027)
    static let line = Color(hex: 0x2A323B)
    static let secondaryText = Color(hex: 0xA9B1BA)
    static let zones = [0x27424D, 0x2F6675, 0x3F8FA0, 0x7CC3CF, 0xE3F6F8].map { Color(hex: $0) }
    static let bodyText = Color(hex: 0xD5DAE0)
    static let chart = Color(hex: 0x4FB3C2)

    static func color(_ kind: PhaseKind) -> Color {
        switch kind {
        case .warmUp: return warmUp
        case .hard: return hard
        case .easy, .coolDown: return easy
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

/// A very large number with the tight line height the mockup uses.
struct BigNumber: View {
    let text: String
    let size: CGFloat
    var body: some View {
        Text(text)
            .font(.rounded(size, .black))
            .monospacedDigit()
            .tracking(-size * 0.03)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .padding(.vertical, -size * 0.12)
    }
}

struct PrimaryButtonLabel: View {
    let title: String
    var size: CGFloat = 18
    var padding: CGFloat = 14
    var body: some View {
        Text(title).font(.rounded(size, .heavy)).foregroundStyle(Theme.background)
            .frame(maxWidth: .infinity).padding(padding)
            .background(.white, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct GhostButtonLabel: View {
    let title: String
    var size: CGFloat = 18
    var padding: CGFloat = 14
    var body: some View {
        Text(title).font(.rounded(size, .heavy)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 2) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14).padding(.horizontal, 16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct CardLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased()).font(.rounded(13, .heavy)).tracking(0.65)
            .foregroundStyle(Theme.secondaryText)
    }
}

/// Ride shape: each phase in its color, 2-point gaps, on one scale so a longer ride has a longer bar.
struct PhaseBar: View {
    let program: Program
    var height: CGFloat = 12
    var body: some View {
        GeometryReader { geo in
            let gaps = CGFloat(program.phases.count - 1) * 2
            let longest = Programs.all.map(\.totalSeconds).max() ?? program.totalSeconds
            let share = CGFloat(program.totalSeconds) / CGFloat(longest)
            let unit = (geo.size.width * share - gaps) / CGFloat(program.totalSeconds)
            HStack(spacing: 2) {
                ForEach(Array(program.phases.enumerated()), id: \.offset) { _, phase in
                    RoundedRectangle(cornerRadius: 3).fill(Theme.color(phase.kind))
                        .frame(width: max(1, unit * CGFloat(phase.seconds)))
                }
            }
        }
        .frame(height: height)
    }
}
