import SwiftUI
import SwiftData
import EchoCore

@main
struct EchoBikeApp: App {
    let container: ModelContainer
    @StateObject private var heartRate: HeartRateHub
    @StateObject private var health: HealthSaver
    @StateObject private var cloud: CloudCopy

    init() {
        let launch = LaunchOptions.current
        Setup.load()
        let schema = Schema([Ride.self, ChangeMarker.self])
        // Without .none, SwiftData turns on CloudKit by itself because the app has an iCloud container,
        // and then refuses to open this store. iCloud copies are made by CloudCopy instead.
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: launch.demo, cloudKitDatabase: .none)
        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not open the ride store: \(error)")
        }
        if launch.demo { DemoData.seed(into: container.mainContext) }
        _heartRate = StateObject(wrappedValue: HeartRateHub(simulatedBPM: launch.simulatedBPM))
        let testFolder = UserDefaults.standard.string(forKey: "cloudTestFolder").map { URL.documentsDirectory.appendingPathComponent($0) }
        let context = container.mainContext
        _cloud = StateObject(wrappedValue: CloudCopy(context: context, testFolder: testFolder, demoState: launch.demo ? launch.cloudState : nil))
        _health = StateObject(wrappedValue: HealthSaver(pretend: launch.demo))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(heartRate)
                .environmentObject(health)
                .environmentObject(cloud)
                .preferredColorScheme(.dark)
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @EnvironmentObject var heartRate: HeartRateHub
    @EnvironmentObject var health: HealthSaver
    @EnvironmentObject var cloud: CloudCopy
    @Environment(\.scenePhase) private var scenePhase
    @Query private var rides: [Ride]
    @Environment(\.modelContext) private var context
    @State private var session: RideSession?
    @State private var result: RideResult?
    @State private var showProgress = false
    @State private var appliedLaunch = false
    @State private var debugSheet: DebugSheet?
    @AppStorage(Setup.doneKey) private var setupDone = false

    var body: some View {
        ZStack {
            if needsSetup {
                SetupView { setupDone = true; Task { await openHealthAndCloud() } }
            } else if let result {
                RideDoneView(result: result) { self.result = nil }
            } else if let session {
                RideContainer(session: session)
            } else {
                HomeView(start: start, showProgress: { showProgress = true })
            }
        }
        .sheet(isPresented: $showProgress) { ProgressScreen() }
        .sheet(item: $debugSheet) { s in
            switch s {
            case .sources: SourceSheet()
            case .mark: MarkChangeSheet()
            case .rides: NavigationStack { AllRidesView() }
            case .detail: NavigationStack { if let r = rides.max(by: { $0.startedAt < $1.startedAt }) { RideDetailView(ride: r) } }
            }
        }
        .onAppear { rides.forEach { $0.addMissingSummary() }; applyLaunch() }
        .task { if !needsSetup { heartRateIfUsed(); await openHealthAndCloud() } }
        .onChange(of: scenePhase) { if scenePhase == .active, !needsSetup { Task { await cloud.sync() } } }
    }

    /// People who already have rides skip setup.
    private var needsSetup: Bool {
        if let forced = LaunchOptions.current.setup { return forced && !setupDone }
        return !setupDone && rides.isEmpty && !LaunchOptions.current.demo
    }

    private func heartRateIfUsed() { if Setup.usesMonitor { heartRate.begin() } }

    private func openHealthAndCloud() async {
        guard !LaunchOptions.current.demo else { return }
        cloud.fillFromHealth = { [weak health] in await health?.fill($0) }
        await health.askOnce()
        await health.addOlderRides(context)
        await cloud.sync()
    }

    private func start(_ program: Program) {
        let s = RideSession(program: program, heartRate: heartRate,
                            lastTime: rides.lastHeldRPM(programID: program.id), highestBefore: rides.highestBPM, skipTo: LaunchOptions.current.skipTo)
        s.onFinish = finished
        session = s
    }

    private func finished(_ s: RideSession) {
        let r = s.result()
        if r.saved {
            context.insert(r.ride)
            try? context.save()
            Task { await cloud.sync() }
            if let f = r.forHealth { Task { await health.save(f) } } else if LaunchOptions.current.demo { Task { await health.savePretend() } }
        }
        result = r
        session = nil
    }

    /// Screens reachable without taps, for comparing against the approved mockup in the simulator.
    private func applyLaunch() {
        guard !appliedLaunch else { return }
        appliedLaunch = true
        let l = LaunchOptions.current
        let program = Programs.program(id: l.programID) ?? Programs.all[0]
        switch l.screen {
        case "start":
            session = RideSession(program: program, heartRate: heartRate, lastTime: l.lastTime, highestBefore: rides.highestBPM, frozenCountdown: 8)
        case "ride", "pause":
            let e = l.elapsed ?? 438
            let s = RideSession(program: program, heartRate: heartRate, lastTime: l.lastTime, highestBefore: rides.highestBPM, frozenElapsed: e,
                                prefill: DemoData.samples(program: program, upTo: e))
            s.forcePaused = l.screen == "pause"
            session = s
        case "done":
            let total = Double(program.totalSeconds)
            finished(RideSession(program: program, heartRate: heartRate, lastTime: l.lastTime, highestBefore: rides.highestBPM, frozenElapsed: total,
                                 prefill: DemoData.samples(program: program, upTo: total)))
        case "progress":
            showProgress = true
        case "live":
            start(program)
        case "rides": debugSheet = .rides
        case "detail": debugSheet = .detail
        case "sources": debugSheet = .sources
        case "mark": debugSheet = .mark
        #if DEBUG
        case "backupcheck":  // saves a backup, deletes everything, restores it, and records what came back
            let before = rides.sorted { $0.startedAt < $1.startedAt }.map(\.file)
            let data = (try? BackupFile(rides: before, notes: []).encoded()) ?? Data()
            rides.forEach(context.delete); try? context.save()
            if let b = try? BackupFile.decode(data) { _ = Backup.restore(b, into: context) }
            let after = ((try? context.fetch(FetchDescriptor<Ride>(sortBy: [SortDescriptor(\.startedAt)]))) ?? []).map(\.file)
            UserDefaults.standard.set("\(before.count) rides, \(data.count) bytes, same: \(before == after)", forKey: "backupCheck")
        #endif
        default:
            break
        }
    }
}

enum DebugSheet: String, Identifiable {
    case sources, mark, rides, detail
    var id: String { rawValue }
}

/// Launch arguments used only for simulator screenshots, for example `-demo YES -screen ride -elapsed 558`.
struct LaunchOptions {
    let demo: Bool
    let screen: String?
    let elapsed: Double?
    let programID: String
    let simulatedBPM: Int?
    let lastTime: Int?
    let skipTo: Double
    let demoDays: Int
    let setup: Bool?
    let cloudState: CloudCopy.State
    let range: ProgressScreen.Range

    static let current: LaunchOptions = {
        let d = UserDefaults.standard
        return LaunchOptions(demo: d.bool(forKey: "demo"),
                             screen: d.string(forKey: "screen"),
                             elapsed: d.object(forKey: "elapsed") == nil ? nil : d.double(forKey: "elapsed"),
                             programID: d.string(forKey: "program") ?? "hard-4",
                             simulatedBPM: d.object(forKey: "bpm") == nil ? nil : d.integer(forKey: "bpm"),
                             lastTime: d.object(forKey: "lastTime") == nil ? nil : d.integer(forKey: "lastTime"),
                             skipTo: d.double(forKey: "skipTo"),
                             demoDays: d.object(forKey: "demoDays") == nil ? 180 : d.integer(forKey: "demoDays"),
                             setup: d.object(forKey: "setup") == nil ? nil : d.bool(forKey: "setup"),
                             cloudState: ["noAccount": .noAccount, "failed": .failed][d.string(forKey: "cloudState") ?? ""] ?? .upToDate,
                             range: d.string(forKey: "range").flatMap(ProgressScreen.Range.init) ?? .all)
    }()
}
