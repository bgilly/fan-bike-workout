import SwiftUI
import EchoCore

/// Chooses the screen for the current moment of a ride.
struct RideContainer: View {
    @ObservedObject var session: RideSession
    @EnvironmentObject var heartRate: HeartRateHub

    var body: some View {
        Group {
            if session.stage == .countdown {
                CountdownView(program: session.program, secondsLeft: session.countdownLeft)
            } else if session.isPaused {
                PauseView(session: session)
            } else {
                let m = session.moment
                if m.showsTakeover, let next = m.next {
                    TakeoverView(next: next, secondsLeft: m.secondsLeftInPhase)
                } else if m.phase.kind == .coolDown {
                    CoolDownView(moment: m, bpm: bpm, rpm: session.shownRPM,
                                 change: session.changeRPM, pause: session.pause)
                } else {
                    PhaseView(moment: m, bpm: bpm, lastTime: session.lastTime, highestBefore: session.highestBefore, pause: session.pause)
                }
            }
        }
        .foregroundStyle(.white)
    }

    private var bpm: Int? { session.isFrozen ? session.samples.last?.bpm : heartRate.currentBPM }
}

struct CountdownView: View {
    let program: Program
    let secondsLeft: Int

    var body: some View {
        let w = program.phases[0]
        VStack(alignment: .leading, spacing: 0) {
            Text("Phone in the holder").font(.rounded(44, .heavy))
            Text("Starting in").font(.rounded(24, .bold)).padding(.top, 4)
            BigNumber(text: "\(secondsLeft)", size: 320)
            Text("Warm-up: \(Programs.easyRPM) rising to \(Programs.steadyRPM) RPM,\nfor \(Format.minutesSeconds(w.seconds))").font(.rounded(24, .bold)).padding(.top, 10)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.warmUp.ignoresSafeArea())
    }
}

/// Words for a phase, used by the ride, takeover and pause screens.
extension Phase {
    var title: String {
        switch kind {
        case .warmUp: return "Warm-up"
        case .hard: return hardCount == 1 ? "Hard" : "Hard \(hardNumber ?? 1) of \(hardCount ?? 1)"
        case .easy: return "Easy"
        case .coolDown: return "Cool-down"
        }
    }
    var nextText: String {
        switch kind {
        case .hard: return "Next: " + title.lowercased()
        default: return "Next: \(seconds / 60) min \(title.lowercased())"
        }
    }
}

struct RideTopLine: View {
    let moment: RideMoment
    var body: some View {
        HStack {
            Text(moment.program.name)
            Spacer()
            Text("\(Format.minutesSeconds(moment.elapsedWholeSeconds)) / \(Format.minutesSeconds(moment.program.totalSeconds))")
                .monospacedDigit()
        }
        .font(.rounded(15, .semibold)).opacity(0.88)
    }
}

struct PauseButton: View {
    let pause: () -> Void
    var body: some View {
        Button(action: pause) {
            Text("Pause").font(.rounded(18, .heavy)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(14)
                .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

extension View {
    func rideScreen(_ kind: PhaseKind) -> some View {
        padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.color(kind).ignoresSafeArea())
    }
}

/// Warm-up, hard and easy screens.
struct PhaseView: View {
    let moment: RideMoment
    let bpm: Int?
    let lastTime: Int?
    let highestBefore: Int?
    let pause: () -> Void

    var body: some View {
        let left = Format.minutesSeconds(moment.secondsLeftInPhase)
        let heart = bpm.map(String.init) ?? "—"
        VStack(alignment: .leading, spacing: 0) {
            RideTopLine(moment: moment)
            Text(moment.phase.title).font(.rounded(40, .heavy)).lineLimit(1).padding(.top, 16)
            Text(subtitle).font(.rounded(19, .semibold)).opacity(0.92).padding(.top, 2)
            if hasMonitor, let s = moment.fitnessReadingSecondsLeft {
                Text("Reading fitness · \(Format.minutesSeconds(s))").font(.rounded(16, .bold)).monospacedDigit()
                    .padding(.vertical, 6).padding(.horizontal, 12)
                    .background(.white.opacity(0.22), in: Capsule())
                    .padding(.top, 12)
            }
            if let rpm = moment.targetRPM {
                BigNumber(text: "\(rpm)", size: 200).padding(.top, 22)
                Text("RPM").font(.rounded(22, .bold)).opacity(0.92)
                HStack(alignment: .top) {
                    KeyValue(key: "Time left", value: left, alignment: .leading)
                    Spacer()
                    if hasMonitor { KeyValue(key: "Heart rate", value: heart, alignment: .trailing) }
                }
                .padding(.top, 26)
            } else {
                BigNumber(text: left, size: 136).padding(.top, 26)
                Text("left").font(.rounded(22, .bold)).opacity(0.92)
                if let lastTime {
                    Text("Last time: \(lastTime) RPM").font(.rounded(30, .bold)).padding(.top, 22)
                } else {
                    Text("First time? Start around \(Programs.firstHardRPM) RPM, then speed up or slow down.")
                        .font(.rounded(24, .bold)).fixedSize(horizontal: false, vertical: true).padding(.top, 22)
                }
                HStack(alignment: .top) {
                    if hasMonitor { KeyValue(key: "Heart rate", value: heart, alignment: .leading) }
                    Spacer()
                    if let bpm, let highestBefore {
                        KeyValue(key: "Zone", value: "\(Zones.zone(bpm: bpm, highest: highestBefore))", alignment: .trailing)
                    }
                }
                .padding(.top, 26)
            }
            Spacer(minLength: 12)
            Text(moment.next?.nextText ?? "Next: ride done").font(.rounded(18, .semibold)).opacity(0.92)
            ProgressBar(fraction: moment.fractionDone).padding(.top, 14)
            PauseButton(pause: pause).padding(.top, 14)
        }
        .rideScreen(moment.phase.kind)
    }

    private var hasMonitor: Bool { bpm != nil || Setup.usesMonitor }

    private var subtitle: String {
        switch moment.phase.kind {
        case .warmUp: return (moment.isHolding ? "Hold " : "Build to ") + "\(Programs.steadyRPM)"
        case .hard: return "Fastest pace you can hold to the end"
        case .easy, .coolDown: return "Pedal easy"
        }
    }
}

/// The cool-down: hold 35 RPM, and record the RPM held on the hard intervals.
struct CoolDownView: View {
    let moment: RideMoment
    let bpm: Int?
    let rpm: Int
    let change: (Int) -> Void
    let pause: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RideTopLine(moment: moment)
            Text("Cool-down").font(.rounded(40, .heavy)).padding(.top, 16)
            Text("Hold \(Programs.easyRPM) RPM").font(.rounded(19, .semibold)).opacity(0.92).padding(.top, 2)
            HStack(alignment: .top) {
                KeyValue(key: "Time left", value: Format.minutesSeconds(moment.secondsLeftInPhase), alignment: .leading)
                Spacer()
                if bpm != nil || Setup.usesMonitor { KeyValue(key: "Heart rate", value: bpm.map(String.init) ?? "—", alignment: .trailing) }
            }
            .padding(.top, 18)
            Spacer(minLength: 12)
            RPMEntry(rpm: rpm, hardCount: moment.program.phases.filter { $0.kind == .hard }.count, change: change)
            PauseButton(pause: pause).padding(.top, 14)
        }
        .rideScreen(.coolDown)
    }
}

/// The RPM held, with one wide bar split into minus and plus: easy to hit when tired.
struct RPMEntry: View {
    let rpm: Int
    let hardCount: Int
    let change: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("RPM you held on the hard \(hardCount == 1 ? "interval" : "intervals")")
                .font(.rounded(22, .bold)).multilineTextAlignment(.center)
            BigNumber(text: "\(rpm)", size: 150).padding(.top, 12)
                .accessibilityIdentifier("heldRPM")
            HStack(spacing: 0) {
                half("minus", "Lower", -1)
                Rectangle().fill(.white.opacity(0.16)).frame(width: 2)
                half("plus", "Higher", 1)
            }
            .frame(height: 132)
            .background(.black.opacity(0.25))
            .clipShape(RoundedRectangle(cornerRadius: 32))
            .padding(.top, 30)
        }
        .frame(maxWidth: .infinity)
    }

    private func half(_ symbol: String, _ label: String, _ d: Int) -> some View {
        Button { change(d) } label: {
            Image(systemName: symbol).font(.system(size: 44, weight: .semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(PressedHalf())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

struct PressedHalf: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(.white)
            .background(.white.opacity(configuration.isPressed ? 0.18 : 0))
    }
}

struct KeyValue: View {
    let key: String
    let value: String
    let alignment: HorizontalAlignment
    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(key.uppercased()).font(.rounded(15, .heavy)).tracking(0.75).opacity(0.85)
            Text(value).font(.rounded(46, .heavy)).monospacedDigit()
        }
    }
}

struct ProgressBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.28))
                Capsule().fill(.white).frame(width: geo.size.width * fraction)
            }
        }
        .frame(height: 8)
    }
}

/// The last 3 seconds before a phase change: the whole screen in the next phase's color.
struct TakeoverView: View {
    let next: Phase
    let secondsLeft: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(next.title) in").font(.rounded(44, .heavy)).lineLimit(2)
            BigNumber(text: "\(secondsLeft)", size: 320)
            Text(detail).font(.rounded(24, .bold)).padding(.top, 10)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.color(next.kind).ignoresSafeArea())
    }

    private var detail: String {
        let time = Format.minutesSeconds(next.seconds)
        return next.kind == .hard ? "Fastest pace you can hold\nfor \(time)" : "\(Programs.easyRPM) RPM\nfor \(time)"
    }
}

struct PauseView: View {
    @ObservedObject var session: RideSession

    var body: some View {
        let m = session.moment
        VStack(alignment: .leading, spacing: 0) {
            Text("Paused").font(.rounded(44, .heavy))
            Text("\(session.program.name) · \(Format.minutesSeconds(m.elapsedWholeSeconds)) of \(Format.minutesSeconds(session.program.totalSeconds)) · \(m.phase.title)")
                .font(.rounded(18, .regular)).foregroundStyle(Theme.secondaryText).padding(.top, 4)
            Button(action: session.resume) { PrimaryButtonLabel(title: "Resume", size: 22, padding: 22) }
                .padding(.top, 40)
            Button(action: session.end) { GhostButtonLabel(title: "End ride") }
                .padding(.top, 12)
            Text(m.phase.kind == .warmUp ? "A ride that ends during the warm-up isn\u{2019}t saved."
                 : "Ending early keeps the minutes you rode. A reading only counts if its whole minute was finished.")
                .font(.rounded(15, .regular)).foregroundStyle(Theme.secondaryText).padding(.top, 12)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.background.ignoresSafeArea())
    }
}
