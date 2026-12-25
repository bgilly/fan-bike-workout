import SwiftUI
import SwiftData
import EchoCore

struct HomeView: View {
    let start: (Program) -> Void
    let showProgress: () -> Void
    @EnvironmentObject var heartRate: HeartRateHub
    @EnvironmentObject var cloud: CloudCopy
    @Query(sort: \Ride.startedAt) private var rides: [Ride]
    @State private var showSources = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Fan Bike").font(.rounded(32, .heavy))
            Button { showSources = true } label: { HeartRateLine() }
                .buttonStyle(.plain).padding(.top, 10)
            CloudWarning(state: rides.isEmpty ? .checking : cloud.state).padding(.top, 12)
            ForEach(Programs.all) { p in
                Button { start(p) } label: { ProgramCard(program: p) }
                    .buttonStyle(.plain).padding(.top, 12)
            }
            Text("Low energy, poor sleep or short on time: go one down.")
                .font(.rounded(15, .regular)).fixedSize(horizontal: false, vertical: true).foregroundStyle(Theme.secondaryText).padding(.top, 10)
            WeekCard(rides: Week.rides(rides, inWeekOf: Date())).padding(.top, 12)
            Spacer(minLength: 12)
            Button(action: showProgress) { GhostButtonLabel(title: "Progress") }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $showSources) { SourceSheet() }
    }
}

struct HeartRateLine: View {
    @EnvironmentObject var heartRate: HeartRateHub

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "heart.fill").font(.system(size: 14))
            (Text(main).font(.rounded(16, .bold))
             + Text(extra).font(.rounded(15, .semibold)).foregroundColor(Theme.secondaryText))
        }
    }

    @AppStorage(Setup.noMonitorKey) private var noMonitor = false
    private var main: String { noMonitor ? "No heart rate monitor · tap to add one" : "Heart rate: " + Self.plain(heartRate.status).lowercasedFirst }

    static func plain(_ status: HeartRateStatus) -> String {
        switch status {
        case .unavailable: return "Bluetooth isn\u{2019}t available"
        case .off: return "Bluetooth is off"
        case .notAllowed: return "Allow Bluetooth in Settings"
        case .searching: return "Looking for your monitor…"
        case let .connecting(n): return "Connecting to \(n)"
        case let .connected(n): return "\(n) connected"
        case let .lost(n): return "\(n) lost, reconnecting"
        }
    }

    private var extra: String {
        if !noMonitor, case .connected = heartRate.status, let bpm = heartRate.currentBPM { return " · \(bpm) bpm" }
        return ""
    }
}

struct ProgramCard: View {
    let program: Program
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { name; Spacer(); minutes }
                VStack(alignment: .leading, spacing: 0) { name; minutes }
            }
            PhaseBar(program: program).padding(.top, 10)
        }
        .padding(.vertical, 14).padding(.horizontal, 16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
        .contentShape(Rectangle())
    }
    private var name: some View { Text(program.name).font(.rounded(21, .heavy)).lineLimit(1) }
    private var minutes: some View {
        Text("\(program.totalSeconds / 60) min").font(.rounded(18, .bold)).foregroundStyle(Theme.secondaryText)
    }
}

struct WeekCard: View {
    let rides: [Ride]
    var body: some View {
        let minutes = Week.hardMinutes(rides)
        Card {
            CardLabel(text: "This week")
            (Text("\(minutes)").font(.rounded(34, .heavy))
             + Text(" hard minutes · \(rides.count) \(rides.count == 1 ? "ride" : "rides")").font(.rounded(18, .bold))
                .foregroundColor(Theme.secondaryText))
                .monospacedDigit()
        }
    }
}

private extension String {
    /// "Looking for" after a colon, but device names keep their capitals.
    var lowercasedFirst: String {
        for w in ["Looking", "Connecting", "Allow"] where hasPrefix(w) { return prefix(1).lowercased() + dropFirst() }
        return self
    }
}

/// The monitor and the steady pace, opened from the line at the top of the home screen.
struct SourceSheet: View {
    @EnvironmentObject var heartRate: HeartRateHub
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Setup.noMonitorKey) private var noMonitor = false
    @State private var pace = Programs.steadyRPM

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Use a heart rate monitor", isOn: Binding(get: { !noMonitor }, set: { noMonitor = !$0; if $0 { heartRate.lookAgain() } }))
                    if !noMonitor {
                        if heartRate.found.isEmpty { Text(HeartRateLine.plain(heartRate.status)).foregroundStyle(Theme.secondaryText) }
                        ForEach(heartRate.found) { d in
                            Button { heartRate.use(d) } label: {
                                HStack { Text(d.name); Spacer(); if heartRate.connectedID == d.id { Image(systemName: "checkmark") } }
                            }
                        }
                    }
                } footer: {
                    Text("A chest strap, an armband, or a watch that broadcasts heart rate over Bluetooth. On a Garmin, turn on Broadcast Heart Rate. Apple Watch can\u{2019}t connect in this version.")
                }
                Section {
                    Stepper("Steady pace: \(pace) RPM", value: $pace, in: 30...70, step: 5)
                } footer: {
                    Text("Held in every warm-up. Easy riding is 15 RPM slower. If you change it, your fitness trend starts again at the new pace.")
                }
                Section {
                    Link("Support", destination: URL(string: "https://fan-bike-workout.pages.dev/support")!)
                    Link("Privacy policy", destination: URL(string: "https://fan-bike-workout.pages.dev/privacy")!)
                }
            }
            .navigationTitle("Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onChange(of: pace) { Setup.set(pace: pace) }
        .onAppear { if !noMonitor { heartRate.lookAgain() } }
        .onDisappear { heartRate.stopLooking() }
    }
}
