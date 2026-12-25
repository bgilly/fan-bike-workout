import CloudKit
import CryptoKit
import Foundation
import SwiftData
import SwiftUI
import os
import EchoCore

/// Keeps a copy of every ride and note in the person's private iCloud database, and brings back any that
/// this phone does not have. The phone's own store stays the source: a copy never changes a ride
/// that is already here, and nothing is ever deleted from iCloud.
///
/// CloudKit, not iCloud Drive: CloudKit is on by default for anyone signed in to iCloud, while
/// iCloud Drive can be off without the person knowing.
@MainActor
final class CloudCopy: ObservableObject {
    enum State: Equatable { case checking, upToDate, noAccount, failed }
    @Published private(set) var state: State = .checking

    private static let log = Logger(subsystem: "com.wawwo.echobike", category: "icloud")
    private let context: ModelContext
    private let store: CopyStore?
    /// Runs after each copy, to find heart rate for rides that came from iCloud without it.
    var fillFromHealth: ((ModelContext) async -> Void)?
    private var accountWatch: NSObjectProtocol?
    private var runningSince: Date?
    private var runAgain = false
    /// iCloud calls can hang without an error. After this long the person is told, and the next check starts afresh.
    private static let patience = 60.0

    /// `testFolder` stands in for iCloud in simulator checks. `demoState` is for sample screens.
    init(context: ModelContext, testFolder: URL? = nil, demoState: State? = nil) {
        self.context = context
        if demoState != nil { store = nil } else if let testFolder { store = FolderStore(folder: testFolder) } else { store = CloudKitStore() }
        if let demoState { state = demoState }
        accountWatch = NotificationCenter.default.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.sync() }
        }
    }

    /// Safe to call at any time. It checks iCloud again each time, so a problem that has been fixed clears itself.
    func sync() async {
        guard let store else { return }
        if let since = runningSince, Date().timeIntervalSince(since) < Self.patience { runAgain = true; return }
        let started = Date()
        runningSince = started
        Task {
            try? await Task.sleep(for: .seconds(Self.patience))
            if runningSince == started { report(.failed, "no answer from iCloud in \(Int(Self.patience)) seconds") }
        }
        repeat { runAgain = false; await syncOnce(store) } while runAgain
        if runningSince == started { runningSince = nil }
    }

    private func report(_ new: State, _ problem: String? = nil) {
        if let problem {
            Self.log.error("iCloud copy: \(problem, privacy: .public)")
            UserDefaults.standard.set("\(Date().formatted(.iso8601)) \(problem)", forKey: "lastCloudProblem")
        }
        state = new
    }

    private func syncOnce(_ store: CopyStore) async {
        do {
            var mine: [String: Data] = [:]
            for r in try context.fetch(FetchDescriptor<Ride>()) { let f = r.file.withoutHeartRate; mine[f.fileName] = try f.encoded() }
            for n in try context.fetch(FetchDescriptor<ChangeMarker>()) { let f = NoteFile(date: n.date, note: n.note); mine[f.fileName] = try f.encoded() }
            let missing = try await store.exchange(mine)
            for (name, data) in missing {
                if name.hasPrefix("ride "), let f = try? RideFile.decode(data) { context.insert(Ride(f)) }
                else if name.hasPrefix("note "), let f = try? NoteFile.decode(data) { context.insert(ChangeMarker(date: f.date, note: f.note)) }
                else { Self.log.error("Could not read \(name, privacy: .public)") }
            }
            if !missing.isEmpty { try context.save() }
            UserDefaults.standard.set(Date(), forKey: "lastCloudCopy")
            report(.upToDate)
            await fillFromHealth?(context)
        } catch CopyProblem.noAccount {
            report(.noAccount, "no iCloud account")
        } catch {
            report(.failed, String(describing: error))
        }
    }
}

enum CopyProblem: Error { case noAccount, damaged(String) }

/// Somewhere copies are kept. `exchange` stores what is new or changed in `mine`, and returns what is not in it.
protocol CopyStore: Sendable {
    func exchange(_ mine: [String: Data]) async throws -> [String: Data]
}

/// One record per ride or note, named like its file, with the whole file in the `data` field.
struct CloudKitStore: CopyStore {
    /// From Config/App.xcconfig. Empty in a build made without iCloud, and then no copies are made.
    static let containerID = Bundle.main.object(forInfoDictionaryKey: "ICloudContainer") as? String ?? ""
    let containerID: String
    init?() { guard !Self.containerID.isEmpty else { return nil }; containerID = Self.containerID }
    static let recordType = "SavedFile"
    private let zone = CKRecordZone.ID(zoneName: "Rides")

    func exchange(_ mine: [String: Data]) async throws -> [String: Data] {
        let container = CKContainer(identifier: containerID)
        switch try await container.accountStatus() {
        case .noAccount, .restricted: throw CopyProblem.noAccount
        default: break
        }
        let db = container.privateCloudDatabase
        _ = try await db.modifyRecordZones(saving: [CKRecordZone(zoneID: zone)], deleting: []).saveResults[zone]?.get()

        // Everything in iCloud: which files are there, whether they are the same, and any not on this phone.
        var there: [String: String] = [:], missing: [String: Data] = [:]
        var token: CKServerChangeToken?, more = true
        while more {
            let page = try await db.recordZoneChanges(inZoneWith: zone, since: token, desiredKeys: ["hash"])
            for (id, result) in page.modificationResultsByID { there[id.recordName] = try result.get().record["hash"] as? String ?? "" }
            token = page.changeToken; more = page.moreComing
        }
        let wanted = there.keys.filter { mine[$0] == nil }.map { CKRecord.ID(recordName: $0, zoneID: zone) }
        for batch in stride(from: 0, to: wanted.count, by: 20).map({ Array(wanted[$0..<min($0 + 20, wanted.count)]) }) {
            for (id, result) in try await db.records(for: batch) {
                guard let data = try result.get()["data"] as? Data else { throw CopyProblem.damaged(id.recordName) }
                missing[id.recordName] = data
            }
        }

        // A request may hold about 2 MB, and a long ride is about 0.15 MB.
        let changed = mine.filter { there[$0.key] != Self.hash($0.value) }.sorted { $0.key < $1.key }
        for batch in stride(from: 0, to: changed.count, by: 8).map({ changed[$0..<min($0 + 8, changed.count)] }) {
            let records = batch.map { name, data in
                let r = CKRecord(recordType: Self.recordType, recordID: CKRecord.ID(recordName: name, zoneID: zone))
                r["data"] = data; r["hash"] = Self.hash(data)
                return r
            }
            let saved = try await db.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys, atomically: false).saveResults
            for (_, r) in saved { _ = try r.get() }
        }
        return missing
    }

    static func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
}

/// A plain folder in place of iCloud, for simulator checks.
struct FolderStore: CopyStore {
    let folder: URL
    func exchange(_ mine: [String: Data]) async throws -> [String: Data] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, data) in mine {
            let url = folder.appendingPathComponent(name)
            if (try? Data(contentsOf: url)) != data { try data.write(to: url, options: .atomic) }
        }
        var found: [String: Data] = [:]
        for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where url.pathExtension == "json" && mine[url.lastPathComponent] == nil { found[url.lastPathComponent] = try Data(contentsOf: url) }
        return found
    }
}

extension Ride {
    var file: RideFile {
        RideFile(startedAt: startedAt, programID: programID, programName: programName, plannedSeconds: plannedSeconds,
                 riddenSeconds: riddenSeconds, hardSeconds: hardSeconds, fitnessBPM: fitnessBPM, recoveryPeak: recoveryPeak,
                 recoveryEnd: recoveryEnd, heldRPM: heldRPM, steadyRPM: steadyRPM, hadHeartRate: hadHeartRate,
                 pauseMarks: (try? JSONDecoder().decode([Double].self, from: pauseMarksJSON)) ?? [],
                 pauseLengths: pauseLengthsJSON.flatMap { try? JSONDecoder().decode([Double].self, from: $0) },
                 samples: samples)
    }
    convenience init(_ f: RideFile) {
        self.init(startedAt: f.startedAt.addingTimeInterval(f.startFraction ?? 0), programID: f.programID, programName: f.programName, plannedSeconds: f.plannedSeconds,
                  riddenSeconds: f.riddenSeconds, hardSeconds: f.hardSeconds, fitnessBPM: f.fitnessBPM, recoveryPeak: f.recoveryPeak,
                  recoveryEnd: f.recoveryEnd, heldRPM: f.heldRPM, steadyRPM: f.steadyRPM, hadHeartRate: f.hadHeartRate, samples: f.samples, pauseMarks: f.pauseMarks, pauseLengths: f.pauseLengths)
    }
}

/// On the home and Ride done screens only while rides are not safe in iCloud.
struct CloudWarning: View {
    let state: CloudCopy.State
    var body: some View {
        if let text {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.icloud.fill").font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    Text(state == .noAccount ? "Your rides are only on this phone" : "Some rides may be only on this phone").font(.rounded(17, .heavy))
                    Text(text).font(.rounded(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12).padding(.horizontal, 14)
            .background(Theme.warmUp, in: RoundedRectangle(cornerRadius: 16))
        }
    }
    private var text: String? {
        switch state {
        case .checking, .upToDate: return nil
        case .noAccount: return "In Settings, sign in at the top, then tap iCloud and turn on Fan Bike under Saved to iCloud. Copying then starts by itself."
        case .failed: return "The latest copy to iCloud didn\u{2019}t finish. The app tries again each time you open it."
        }
    }
}
