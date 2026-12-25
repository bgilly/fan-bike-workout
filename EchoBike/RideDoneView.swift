import SwiftUI
import SwiftData
import EchoCore

struct RideDoneView: View {
    let result: RideResult
    let done: () -> Void
    @EnvironmentObject private var health: HealthSaver
    @EnvironmentObject private var cloud: CloudCopy
    @Environment(\.modelContext) private var context
    @Query(sort: \Ride.startedAt) private var allRides: [Ride]
    @State private var editRPM = false

    private var rides: [Ride] { allRides.filter(\.isCurrentProgram) }

    var body: some View {
        let r = result.ride
        VStack(alignment: .leading, spacing: 0) {
            Text(result.saved ? "Ride done" : "Ride ended").font(.rounded(32, .heavy))
            Text("\(r.programName) · \(Format.minutesSeconds(Int(r.riddenSeconds))) · \(r.startedAt.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
                .font(.rounded(15, .regular)).foregroundStyle(Theme.secondaryText).padding(.top, 4)
            if result.saved { savedRide(r) } else { notSaved }
            Spacer(minLength: 12)
            Button(action: done) { PrimaryButtonLabel(title: "Done") }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $editRPM) {
            EditRPMSheet(rpm: r.heldRPM ?? result.lastTime ?? RideSession.firstRideRPM, hardCount: result.program.phases.filter { $0.kind == .hard }.count) {
                r.heldRPM = $0
                try? context.save()
                Task { await cloud.sync() }
            }
        }
    }

    private var notSaved: some View {
        Card {
            Text("Not saved · ended during warm-up").font(.rounded(24, .heavy))
            Text("Progress and this week\u{2019}s ride count leave it out. Nothing goes to Apple Health.")
                .font(.rounded(15, .regular)).foregroundStyle(Theme.secondaryText).padding(.top, 4)
        }
        .padding(.top, 12)
    }

    @ViewBuilder private func savedRide(_ r: Ride) -> some View {
        HealthLine(state: health.state).padding(.top, 12)
        CloudWarning(state: cloud.state).padding(.top, 8)
        if !result.hardPeaks.isEmpty {
            Button { editRPM = true } label: {
                Card {
                    CardLabel(text: "Hard intervals")
                    if let held = r.heldRPM {
                        reading("\(held) RPM", "held")
                    } else {
                        reading("Not recorded", "")
                    }
                    note([result.lastTime.map { "Last time: \($0) RPM" }, r.heldRPM == nil ? "tap to add" : "tap to change"]
                        .compactMap { $0 }.joined(separator: " · "))
                    if result.hardPeaks.contains(where: { $0 != nil }) {
                        note("Highest heart rate\(result.hardPeaks.count > 1 ? " in each" : ""): "
                             + result.hardPeaks.map { $0.map(String.init) ?? "—" }.joined(separator: " · "))
                    }
                }
            }
            .buttonStyle(.plain).padding(.top, 12)
        }
        if r.hadHeartRate == true || Setup.usesMonitor { heartCards }
        Card {
            CardLabel(text: "Hard minutes")
            reading("\(r.hardSeconds / 60)", "today · \(Week.hardMinutes(Week.rides(rides, inWeekOf: r.startedAt))) this week")
        }
        .padding(.top, 12)
        if r.hadHeartRate != true && !Setup.usesMonitor {
            Card {
                CardLabel(text: "See more with a heart rate monitor")
                Text("Add one to see whether your heart is getting fitter at the same pace.").font(.rounded(15, .regular)).foregroundStyle(Theme.bodyText)
            }
            .padding(.top, 12)
        }
    }

    @ViewBuilder private var heartCards: some View {
        Card {
            CardLabel(text: "Fitness · heart rate at \(Programs.steadyRPM) RPM")
            switch result.fitness {
            case let .success(v):
                reading("\(Int(v.rounded()))", "bpm · lower is fitter")
                note(average(rides.filter(\.isAtSteadyPace).compactMap(\.fitnessBPM)))
            case let .failure(why):
                reading("No reading", "")
                note(why.text)
            }
        }
        .padding(.top, 12)
        Card {
            CardLabel(text: "Heart-rate drop · in 1 minute")
            switch result.recovery {
            case let .success(v):
                reading("\(v.drop)", "beats · higher is better")
                note(average(rides.compactMap(\.recoveryDrop).map(Double.init)))
            case let .failure(why):
                reading("No reading", "")
                note(why.text)
            }
        }
        .padding(.top, 12)
    }

    private func reading(_ value: String, _ unit: String) -> some View {
        (Text(value).font(.rounded(34, .heavy))
         + Text(unit.isEmpty ? "" : " " + unit).font(.rounded(18, .bold)).foregroundColor(Theme.secondaryText))
            .monospacedDigit()
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.rounded(14, .regular)).foregroundStyle(Theme.secondaryText)
    }

    /// Average of the last 5 readings, this ride included.
    private func average(_ values: [Double]) -> String {
        let last = values.suffix(5)
        guard last.count > 1 else { return "Your first reading. The trend starts with your next ride." }
        let mean = Int((last.reduce(0, +) / Double(last.count)).rounded())
        return last.count == 5 ? "Average of your last 5 rides: \(mean)" : "Average of your \(last.count) rides so far: \(mean)"
    }
}

struct HealthLine: View {
    let state: HealthSaver.State
    var body: some View {
        switch state {
        case .idle, .saving: line("Saving to Apple Health…")
        case .saved:
            (Text("✓ ").foregroundColor(.green) + Text("Saved to Apple Health")).font(.rounded(15, .bold))
        case .notAllowed: line("Not in Apple Health. Turn it on in the Health app: your picture > Apps > Fan Bike.")
        case .failed: line("Apple Health didn\u{2019}t accept this ride. It is saved in this app.")
        }
    }
    private func line(_ t: String) -> some View {
        Text(t).font(.rounded(15, .bold)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
    }
}

/// Used on Ride done and on past rides.
struct EditRPMSheet: View {
    @State var rpm: Int
    let hardCount: Int
    let save: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 24) {
            RPMEntry(rpm: rpm, hardCount: hardCount) { rpm = min(120, max(30, rpm + $0)) }
            Button { save(rpm); dismiss() } label: { PrimaryButtonLabel(title: "Save") }
        }
        .foregroundStyle(.white)
        .padding(22)
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.easy)
    }
}
