import SwiftUI
import SwiftData
import Charts
import EchoCore

/// Answers "is this working?" from the first weeks to years later.
struct ProgressScreen: View {
    enum Range: String, CaseIterable, Identifiable {
        case threeMonths = "3 months", year = "1 year", all = "All"
        var id: String { rawValue }
        var months: Int? { self == .threeMonths ? 3 : self == .year ? 12 : nil }
    }

    @EnvironmentObject private var cloud: CloudCopy
    @Query(sort: \Ride.startedAt) private var allRides: [Ride]
    @Query(sort: \ChangeMarker.date) private var markers: [ChangeMarker]
    @State private var range = LaunchOptions.current.range
    @State private var chosenLength: String?
    @State private var showMark = false

    private var rides: [Ride] { allRides.filter(\.isCurrentProgram) }

    /// The length picked, or else the one recorded most often.
    private var length: Program {
        if let chosenLength, let p = Programs.program(id: chosenLength) { return p }
        let counts = Dictionary(grouping: rides.filter { $0.heldRPM != nil }, by: \.programID).mapValues(\.count)
        return Programs.all.max { (counts[$0.id] ?? 0) < (counts[$1.id] ?? 0) } ?? Programs.all[0]
    }

    var body: some View {
        let fitness = rides.filter(\.isAtSteadyPace).compactMap { r in r.fitnessBPM.map { DatedValue(date: r.startedAt, value: $0) } }
        let length = length
        let rpm = rides.filter { $0.programID == length.id }.compactMap { r in r.heldRPM.map { DatedValue(date: r.startedAt, value: Double($0)) } }
        let span = shownDates
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Progress").font(.rounded(32, .heavy))
                    Picker("Range", selection: $range) { ForEach(Range.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented)
                    Card {
                        CardLabel(text: "First month and latest month")
                        HStack(alignment: .top, spacing: 10) {
                            thenAndNow(fitness, "Heart rate at \(Programs.steadyRPM) RPM. Lower is fitter.")
                            thenAndNow(rpm, "RPM held, \(length.name.lowercased()). Higher is fitter.")
                        }
                    }
                    Card {
                        CardLabel(text: "Heart rate at \(Programs.steadyRPM) RPM")
                        TrendChart(points: fitness, markers: markers, span: span,
                                   empty: Setup.usesMonitor ? "Your first reading comes from a ride that finishes the warm-up." : "Needs a heart rate monitor.")
                    }
                    Card {
                        Menu {
                            ForEach(Programs.all) { p in Button(p.name) { chosenLength = p.id } }
                        } label: {
                            HStack(spacing: 4) {
                                CardLabel(text: "RPM held · \(length.name)")
                                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondaryText)
                            }
                            .contentShape(Rectangle())
                        }
                        TrendChart(points: rpm, markers: markers, span: span, empty: "Nothing recorded yet for this length.")
                    }
                    Card {
                        CardLabel(text: "Minutes in each heart rate zone, by month")
                        ZoneMonths(rides: allRides, span: span)
                    }
                    NavigationLink { AllRidesView() } label: { GhostButtonLabel(title: "All rides") }
                    Button { showMark = true } label: { GhostButtonLabel(title: "Mark a change (medication, illness)", size: 16) }
                    CloudLine(state: cloud.state).frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 16)
            }
            .foregroundStyle(.white)
            .background(Theme.background.ignoresSafeArea())
        }
        .presentationBackground(Theme.background)
        .sheet(isPresented: $showMark) { MarkChangeSheet() }
    }

    /// At least a month wide, so the first few rides do not fill the whole chart.
    private var shownDates: ClosedRange<Date> {
        let now = Date(), day = 86400.0
        let first = min(allRides.first?.startedAt ?? now, now.addingTimeInterval(-30 * day))
        guard let m = range.months, let from = Calendar.current.date(byAdding: .month, value: -m, to: now) else { return first...now }
        return max(first, from)...now
    }

    private func thenAndNow(_ v: [DatedValue], _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let r = LongTerm.firstAndLatestMonth(v) {
                (Text("\(Int(r.first.rounded())) → ").font(.rounded(20, .bold)).foregroundColor(Theme.secondaryText)
                 + Text("\(Int(r.latest.rounded()))").font(.rounded(29, .heavy))).monospacedDigit()
            } else {
                Text("After 8 weeks").font(.rounded(20, .bold)).foregroundStyle(Theme.secondaryText)
            }
            Text(caption).font(.rounded(14, .regular)).foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CloudLine: View {
    let state: CloudCopy.State
    var body: some View {
        Text(text).font(.rounded(14, .regular)).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
    }
    private var text: String {
        switch state {
        case .checking: return "Checking iCloud…"
        case .upToDate: return "All rides are copied to iCloud"
        case .noAccount: return "Not copied to iCloud. The home screen says how to turn it on."
        case .failed: return "The latest copy to iCloud didn\u{2019}t finish. The app tries again each time you open it."
        }
    }
}

struct TrendChart: View {
    let points: [DatedValue]
    let markers: [ChangeMarker]
    let span: ClosedRange<Date>
    let empty: String

    var body: some View {
        let shown = points.filter { span.contains($0.date) }
        if shown.isEmpty {
            Text(points.isEmpty ? empty : "No rides in this range.").font(.rounded(14, .regular)).foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 60)
        } else {
            // Averaged over all rides first, so the line does not change with the range.
            let lines = LongTerm.runs(points).map { run in
                zip(run, Trend.rollingMean(run.map(\.value))).map { DatedValue(date: $0.date, value: $1) }.filter { span.contains($0.date) }
            }
            Chart {
                ForEach(shown, id: \.date) { p in
                    PointMark(x: .value("Date", p.date), y: .value("Value", p.value))
                        .foregroundStyle(Theme.chart.opacity(0.45)).symbolSize(shown.count > 60 ? 14 : 34)
                }
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    ForEach(line, id: \.date) { p in
                        LineMark(x: .value("Date", p.date), y: .value("Average", p.value), series: .value("Run", i))
                            .foregroundStyle(Theme.chart)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                }
                ForEach(markers.filter { span.contains($0.date) }) { m in
                    RuleMark(x: .value("Change", m.date))
                        .foregroundStyle(Theme.secondaryText)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .annotation(position: .top, alignment: .center, spacing: 2, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                            Text(m.note).font(.rounded(11, .regular)).foregroundStyle(Theme.secondaryText)
                        }
                }
            }
            .chartYScale(domain: domain(shown.map(\.value)))
            .chartXScale(domain: span, range: .plotDimension(endPadding: 6))
            .chartXAxis { monthAxis(span) }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel().foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(height: 120).padding(.top, markers.contains { span.contains($0.date) } ? 20 : 8)
        }
    }

    private func domain(_ v: [Double]) -> ClosedRange<Double> {
        let lo = (((v.min() ?? 0) - 4) / 5).rounded(.down) * 5, hi = (((v.max() ?? 10) + 4) / 5).rounded(.up) * 5
        return lo...hi
    }
}

/// Days for a short span, months for up to about 2 years, then years. A date too close to the right
/// edge to fit its label is left out.
@AxisContentBuilder
func monthAxis(_ span: ClosedRange<Date>) -> some AxisContent {
    let days = span.days
    let (unit, step): (Calendar.Component, Int) = days < 60 ? (.day, 10) : days < 220 ? (.month, 1) : days < 400 ? (.month, 2) : days < 750 ? (.month, 4) : (.year, 1)
    AxisMarks(values: axisDates(span, unit, step)) { _ in
        AxisValueLabel(format: unit == .day ? .dateTime.month(.abbreviated).day() : unit == .month ? .dateTime.month(.abbreviated) : .dateTime.year(), anchor: .top)
            .foregroundStyle(Theme.secondaryText)
    }
}

func axisDates(_ span: ClosedRange<Date>, _ unit: Calendar.Component, _ step: Int) -> [Date] {
    let c = Calendar.current, edge = 0.05 * span.days * 86400
    guard var d = c.dateInterval(of: unit, for: span.lowerBound)?.start else { return [] }
    var out: [Date] = []
    while d <= span.upperBound.addingTimeInterval(-edge) {
        if d >= span.lowerBound.addingTimeInterval(edge) { out.append(d); d = c.date(byAdding: unit, value: step, to: d) ?? .distantFuture }
        else { d = c.date(byAdding: unit, value: 1, to: d) ?? .distantFuture }
    }
    return out
}

extension ClosedRange<Date> {
    var days: Double { upperBound.timeIntervalSince(lowerBound) / 86400 }
}

struct ZoneMonths: View {
    let rides: [Ride]
    let span: ClosedRange<Date>

    private struct Bar: Identifiable { let month: Date; let zone: Int; let minutes: Double; var id: String { "\(month) \(zone)" } }

    var body: some View {
        if let highest = rides.highestBPM {
            let bars = bars(highest)
            Chart(bars) { b in
                BarMark(x: .value("Month", b.month, unit: .month), y: .value("Minutes", b.minutes))
                    .foregroundStyle(Theme.zones[b.zone])
            }
            .chartXScale(domain: monthSpan)
            .chartXAxis {
                AxisMarks(values: .stride(by: monthSpan.days < 750 ? .month : .year, count: monthSpan.days < 250 || monthSpan.days >= 750 ? 1 : monthSpan.days < 430 ? 2 : 4)) { _ in
                    AxisValueLabel(format: monthSpan.days < 750 ? .dateTime.month(.narrow) : .dateTime.year(), centered: monthSpan.days < 750).foregroundStyle(Theme.secondaryText)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel().foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(height: 120).padding(.top, 8)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), alignment: .leading)], alignment: .leading, spacing: 4) {
                ForEach(0..<5, id: \.self) { z in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3).fill(Theme.zones[z]).frame(width: 10, height: 10)
                        Text(Zones.names[z]).font(.rounded(12, .semibold))
                    }
                }
            }
            .padding(.top, 6)
            Text("Percentages of \(highest), your highest heart rate so far.")
                .font(.rounded(14, .regular)).foregroundStyle(Theme.secondaryText).padding(.top, 4)
        } else {
            Text("Shows after a ride with heart rate.").font(.rounded(14, .regular)).foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, minHeight: 60)
        }
    }

    /// Whole months, so the first and last bars are not cut off.
    private var monthSpan: ClosedRange<Date> {
        let c = Calendar.current
        let a = c.dateInterval(of: .month, for: span.lowerBound)?.start ?? span.lowerBound
        let b = c.dateInterval(of: .month, for: span.upperBound)?.end ?? span.upperBound
        return a...b
    }

    private func bars(_ highest: Int) -> [Bar] {
        let c = Calendar.current
        var total: [Date: [Double]] = [:]
        for r in rides where monthSpan.contains(r.startedAt) {
            guard let h = r.heartSummary, let m = c.dateInterval(of: .month, for: r.startedAt)?.start else { continue }
            let z = Zones.seconds(h, highest: highest)
            total[m] = zip(total[m] ?? [0, 0, 0, 0, 0], z).map(+)
        }
        return total.sorted { $0.key < $1.key }.flatMap { m, z in z.enumerated().map { Bar(month: m, zone: $0, minutes: $1 / 60) } }
    }
}

struct MarkChangeSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Date", selection: $date, displayedComponents: .date)
                TextField("What changed", text: $note)
            }
            .navigationTitle("Mark a change")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        context.insert(ChangeMarker(date: date, note: note.trimmingCharacters(in: .whitespaces)))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(note.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
