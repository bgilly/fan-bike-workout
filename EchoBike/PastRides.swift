import SwiftUI
import SwiftData
import Charts
import EchoCore
import UniformTypeIdentifiers

struct AllRidesView: View {
    @EnvironmentObject private var cloud: CloudCopy
    @Query(sort: \Ride.startedAt, order: .reverse) private var rides: [Ride]
    @Query private var notes: [ChangeMarker]
    @Environment(\.modelContext) private var context
    @State private var saving = false
    @State private var restoring = false
    @State private var backup: BackupDocument?
    @State private var message: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                Text("All rides").font(.rounded(32, .heavy))
                Text("\(rides.count) \(rides.count == 1 ? "ride" : "rides")").font(.rounded(15, .regular)).foregroundStyle(Theme.secondaryText)
                missingNotice
                ForEach(rides) { r in
                    NavigationLink { RideDetailView(ride: r) } label: { row(r) }.buttonStyle(.plain)
                }
                CloudLine(state: cloud.state).frame(maxWidth: .infinity).padding(.top, 8)
                Button { backup = makeBackup(); saving = backup != nil } label: { GhostButtonLabel(title: "Save a backup file") }.padding(.top, 4)
                Button { restoring = true } label: { GhostButtonLabel(title: "Restore from a backup file") }
            }
            .padding(.horizontal, 22).padding(.bottom, 16)
        }
        .foregroundStyle(.white)
        .background(Theme.background.ignoresSafeArea())
        .fileExporter(isPresented: $saving, document: backup, contentType: .json,
                      defaultFilename: "Fan Bike backup \(Date().formatted(.iso8601.year().month().day()))") { r in
            if case .failure = r { message = "The backup file wasn\u{2019}t saved." }
        }
        .fileImporter(isPresented: $restoring, allowedContentTypes: [.json]) { r in if case let .success(url) = r { message = restore(url) } }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
    }

    @ViewBuilder private var missingNotice: some View {
        let n = rides.filter(\.isMissingHeartRate).count
        if n > 0 {
            VStack(alignment: .leading, spacing: 2) {
                Text(n == 1 ? "1 ride is missing heart rate" : "\(n) rides are missing heart rate").font(.rounded(17, .heavy))
                Text("It\u{2019}s kept in Apple Health. Open the Health app, tap your picture, then Apps, then Fan Bike, and turn everything on. If this is a new phone, it can take a while to arrive.")
                    .font(.rounded(15, .semibold)).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 13).padding(.horizontal, 14)
            .background(Theme.warmUp, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func makeBackup() -> BackupDocument? {
        let b = BackupFile(rides: rides.map(\.file), notes: notes.map { NoteFile(date: $0.date, note: $0.note) })
        return (try? b.encoded()).map(BackupDocument.init)
    }

    private func restore(_ url: URL) -> String {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let b = try? BackupFile.decode(data) else { return "That isn\u{2019}t a Fan Bike backup file." }
        let (added, filled) = Backup.restore(b, into: context)
        Task { await cloud.sync() }
        return added + filled == 0 ? "Everything in that file is already here." : "Rides added: \(added). Heart rate restored: \(filled)."
    }

    private func row(_ r: Ride) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(r.startedAt.formatted(Ride.dateStyle)).font(.rounded(17, .bold))
                Text(r.programName).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            if let rpm = r.heldRPM { Text("\(rpm) RPM").font(.rounded(17, .heavy)) }
            else { Text(r.isCurrentProgram ? "Not recorded" : "Old program").font(.rounded(15, .semibold)).foregroundStyle(Theme.secondaryText) }
        }
        .padding(.vertical, 11).padding(.horizontal, 14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

extension Ride {
    static var dateStyle: Date.FormatStyle { .dateTime.weekday(.abbreviated).month(.abbreviated).day().year() }
}

struct RideDetailView: View {
    let ride: Ride
    @EnvironmentObject private var cloud: CloudCopy
    @Environment(\.modelContext) private var context
    @Query private var rides: [Ride]
    @State private var editRPM = false
    @State private var samples: [HeartSample] = []

    private var program: Program? { Programs.program(id: ride.programID) }
    private var hardCount: Int { program?.phases.filter { $0.kind == .hard }.count ?? 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ride.startedAt.formatted(Ride.dateStyle)).font(.rounded(30, .heavy))
                    Text("\(ride.programName) · \(Format.minutesSeconds(Int(ride.riddenSeconds)))")
                        .font(.rounded(15, .regular)).foregroundStyle(Theme.secondaryText)
                }
                if program != nil, ride.hardSeconds >= 240 {
                    Button { editRPM = true } label: {
                        Card {
                            CardLabel(text: "RPM held")
                            Text(ride.heldRPM.map(String.init) ?? "Not recorded").font(.rounded(34, .heavy))
                            + Text(ride.heldRPM == nil ? "  tap to add" : "  tap to change").font(.rounded(18, .bold)).foregroundColor(Theme.secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if samples.isEmpty {
                    Card { Text("No heart rate was recorded on this ride.").font(.rounded(15, .regular)).foregroundStyle(Theme.secondaryText) }
                } else {
                    Card {
                        CardLabel(text: "Heart rate")
                        curve
                        if let program {
                            ForEach(Array(PhaseHeart.all(program: program, samples: samples, riddenSeconds: ride.riddenSeconds).enumerated()), id: \.offset) { _, p in
                                HStack {
                                    Text(p.phase.title).foregroundStyle(Theme.secondaryText).frame(width: 96, alignment: .leading)
                                    Text("average \(p.average)")
                                    Spacer()
                                    Text("highest \(p.highest)")
                                }
                                .font(.rounded(15, .bold)).monospacedDigit().padding(.top, 5)
                            }
                        }
                    }
                    if let h = ride.heartSummary, let top = rides.highestBPM { zones(h, top) }
                }
            }
            .padding(.horizontal, 22).padding(.bottom, 16)
        }
        .foregroundStyle(.white)
        .background(Theme.background.ignoresSafeArea())
        .onAppear { samples = HeartSummary.usable(ride.samples) }
        .sheet(isPresented: $editRPM) {
            EditRPMSheet(rpm: ride.heldRPM ?? RideSession.firstRideRPM, hardCount: hardCount) {
                ride.heldRPM = $0
                try? context.save()
                Task { await cloud.sync() }
            }
        }
    }

    private var curve: some View {
        let low = Double(samples.map(\.bpm).min() ?? 60) - 5, high = Double(samples.map(\.bpm).max() ?? 180) + 5
        // About one point per 3 pixels is all the screen can show.
        let step = max(1, samples.count / 300)
        return Chart {
            if let program {
                ForEach(Array(program.phases.enumerated()), id: \.offset) { i, p in
                    let start = Double(program.start(ofPhase: i))
                    if start < ride.riddenSeconds {
                        RectangleMark(xStart: .value("Start", start / 60), xEnd: .value("End", min(start + Double(p.seconds), ride.riddenSeconds) / 60),
                                      yStart: .value("Low", low), yEnd: .value("High", high))
                            .foregroundStyle(Theme.color(p.kind).opacity(0.45))
                    }
                }
            }
            ForEach(Array(stride(from: 0, to: samples.count, by: step)), id: \.self) { i in
                LineMark(x: .value("Minute", samples[i].t / 60), y: .value("Heart rate", samples[i].bpm))
                    .foregroundStyle(.white).lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
        }
        .chartYScale(domain: low...high)
        .chartXScale(domain: 0...max(1, ride.riddenSeconds / 60))
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { v in AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m)) min") } }.foregroundStyle(Theme.secondaryText) } }
        .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { _ in AxisValueLabel().foregroundStyle(Theme.secondaryText) } }
        .frame(height: 170).padding(.top, 8)
    }

    private func zones(_ h: HeartSummary, _ top: Int) -> some View {
        let z = Zones.seconds(h, highest: top), most = max(1, z.max() ?? 1)
        return Card {
            CardLabel(text: "Time in each zone")
            ForEach((0..<5).reversed(), id: \.self) { i in
                HStack(spacing: 8) {
                    Text(Zones.names[i]).frame(width: 112, alignment: .leading)
                    RoundedRectangle(cornerRadius: 4).fill(Theme.zones[i]).frame(width: max(2, 110 * z[i] / most), height: 14)
                    Text(Format.minutesSeconds(Int(z[i].rounded()))).monospacedDigit()
                }
                .font(.rounded(15, .bold)).padding(.top, 5)
            }
            Text("Zones are percentages of \(top), the highest heart rate you have held for 5 seconds on any ride.")
                .font(.rounded(14, .regular)).foregroundStyle(Theme.secondaryText).padding(.top, 6)
        }
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

@MainActor
enum Backup {
    /// Adds rides and notes that are not here, and heart rate to rides that lack it. Changes nothing else.
    static func restore(_ b: BackupFile, into context: ModelContext) -> (added: Int, filled: Int) {
        let rides = (try? context.fetch(FetchDescriptor<Ride>())) ?? []
        let byName = Dictionary(rides.map { ($0.file.fileName, $0) }, uniquingKeysWith: { a, _ in a })
        var added = 0, filled = 0
        for f in b.rides {
            if let r = byName[f.fileName] {
                if r.samples.isEmpty, !f.samples.isEmpty { r.take(f); r.hadHeartRate = true; filled += 1 }
            } else { context.insert(Ride(f)); added += 1 }
        }
        let known = Set(((try? context.fetch(FetchDescriptor<ChangeMarker>())) ?? []).map { NoteFile(date: $0.date, note: $0.note).fileName })
        for n in b.notes where !known.contains(n.fileName) { context.insert(ChangeMarker(date: n.date, note: n.note)) }
        try? context.save()
        return (added, filled)
    }
}
