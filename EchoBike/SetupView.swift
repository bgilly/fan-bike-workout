import SwiftUI
import SwiftData
import EchoCore

/// What the person chose in setup.
enum Setup {
    static let doneKey = "setupDone", paceKey = "steadyRPM", noMonitorKey = "noMonitor"
    static func load() {
        let v = UserDefaults.standard.integer(forKey: paceKey)
        if Programs.steadyChoices.contains(v) { Programs.steadyRPM = v }
    }
    static func set(pace: Int) {
        Programs.steadyRPM = pace
        UserDefaults.standard.set(pace, forKey: paceKey)
    }
    static var usesMonitor: Bool { !UserDefaults.standard.bool(forKey: noMonitorKey) }
}

/// First launch: what it is, the monitor, the steady pace.
struct SetupView: View {
    let done: () -> Void
    @EnvironmentObject private var heartRate: HeartRateHub
    @EnvironmentObject private var health: HealthSaver
    @AppStorage(Setup.noMonitorKey) private var noMonitor = false
    @State private var step = LaunchOptions.current.screen.flatMap { ["monitor": 1, "pace": 2][$0] } ?? 0
    @State private var pace = Programs.steadyRPM

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch step {
            case 0: welcome
            case 1: monitor
            default: steady
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background.ignoresSafeArea())
    }

    private func title(_ t: String) -> some View { Text(t).font(.rounded(34, .heavy)).fixedSize(horizontal: false, vertical: true) }
    private func say(_ t: String) -> some View {
        Text(t).font(.rounded(18, .medium)).foregroundStyle(Theme.bodyText).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
    }
    private func small(_ t: String) -> some View {
        Text(t).font(.rounded(15, .medium)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
    }
    private func button(_ t: String, _ act: @escaping () -> Void) -> some View { Button(action: act) { PrimaryButtonLabel(title: t) } }

    @ViewBuilder private var welcome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                title("One workout for your fan bike")
                say("Short, hard intervals that make your heart stronger.")
                part(Theme.warmUp, "Warm up", "8 minutes, building to a steady pace").padding(.top, 14)
                part(Theme.hard, "Ride hard", "4 minutes, as fast as you can hold").padding(.top, 10)
                part(Theme.easy, "Pedal easy", "3 minutes, then ride hard again or finish").padding(.top, 10)
                say("Do 1 to 4 hard intervals, in 15 to 36 minutes. Your bike needs to show RPM.")
            }
        }
        button("Continue") { heartRate.begin(); step = 1 }
    }

    private func part(_ color: Color, _ name: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 5).fill(color).frame(width: 14, height: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.rounded(19, .heavy))
                Text(text).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 15).padding(.horizontal, 16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder private var monitor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                title("Put on your heart rate monitor")
                say("A chest strap, an armband, or a watch that broadcasts heart rate over Bluetooth, such as many Garmins.")
                if heartRate.found.isEmpty { row(HeartRateLine.plain(heartRate.status), "", false).padding(.top, 14) }
                ForEach(heartRate.found) { d in
                    Button { heartRate.use(d) } label: {
                        let on = heartRate.connectedID == d.id
                        row(d.name, on ? (heartRate.currentBPM.map { "\($0) bpm ✓" } ?? "Connecting…") : "Tap to use", on)
                    }
                    .padding(.top, 10)
                }
                small("Don\u{2019}t see yours? Make sure it\u{2019}s on and not connected to another app. On a Garmin, turn on Broadcast Heart Rate.")
                small("Apple Watch can\u{2019}t connect in this version.")
            }
        }
        button("Continue") { noMonitor = heartRate.connectedID == nil && heartRate.found.isEmpty; next() }
        Button { noMonitor = true; next() } label: {
            Text("Ride without a monitor").font(.rounded(17, .bold)).foregroundStyle(Theme.bodyText).frame(maxWidth: .infinity).padding(.vertical, 14)
        }
    }

    private func next() { step = 2; Task { await health.askOnce() } }

    private func row(_ name: String, _ detail: String, _ on: Bool) -> some View {
        HStack { Text(name); Spacer(); Text(detail).foregroundStyle(on ? .white : Theme.secondaryText).monospacedDigit() }
            .font(.rounded(18, .bold)).padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white, lineWidth: on ? 2.5 : 0))
    }

    @ViewBuilder private var steady: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                title("Choose your steady pace")
                say("You\u{2019}ll hold this in every warm-up. Pick a pace where you can still talk in short sentences.")
                PaceEntry(pace: $pace).padding(.top, 22)
                small("Not sure? Start at 50 and change it after your first ride. Then keep it the same, so you can compare your rides.")
            }
        }
        button("Done") { Setup.set(pace: pace); done() }
    }
}

struct PaceEntry: View {
    @Binding var pace: Int
    var body: some View {
        VStack(spacing: 0) {
            BigNumber(text: "\(pace)", size: 150).accessibilityIdentifier("steadyPace")
            Text("RPM").font(.rounded(22, .bold)).padding(.top, 8)
            HStack(spacing: 0) {
                half("minus", "Slower", -5)
                Rectangle().fill(Theme.line).frame(width: 2)
                half("plus", "Faster", 5)
            }
            .frame(height: 112).background(Theme.card).clipShape(RoundedRectangle(cornerRadius: 28)).padding(.top, 18)
        }
        .frame(maxWidth: .infinity)
    }
    private func half(_ symbol: String, _ label: String, _ d: Int) -> some View {
        Button { if Programs.steadyChoices.contains(pace + d) { pace += d } } label: {
            Image(systemName: symbol).font(.system(size: 34, weight: .semibold)).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(PressedHalf()).accessibilityLabel(label)
    }
}
