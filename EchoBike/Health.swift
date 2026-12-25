import Foundation
import HealthKit
import SwiftData
import os
import EchoCore

/// Saves finished rides to Apple Health as indoor cycling workouts with their heart rate.
/// It reads back only heart rate this app wrote, to restore rides on a new phone.
@MainActor
final class HealthSaver: ObservableObject {
    enum State: Equatable { case idle, saving, saved, notAllowed, failed }
    @Published private(set) var state: State = .idle

    private static let log = Logger(subsystem: "com.wawwo.echobike", category: "health")
    private let store = HKHealthStore()
    private let heartRate = HKQuantityType(.heartRate)
    private let pretend: Bool

    /// `pretend` is for sample screens: it shows the saved line and writes nothing.
    init(pretend: Bool) { self.pretend = pretend }

    func askOnce() async {
        guard !pretend, HKHealthStore.isHealthDataAvailable() else { return }
        do {
            try await store.requestAuthorization(toShare: [HKQuantityType.workoutType(), heartRate], read: [heartRate])
        } catch {
            Self.log.error("Health permission request failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Asking for permission status waits on the Health service, so it must never run on the main thread:
    /// a slow Health service froze the Ride done screen.
    private nonisolated static func status(_ store: HKHealthStore, _ type: HKObjectType) async -> HKAuthorizationStatus {
        await Task.detached { store.authorizationStatus(for: type) }.value
    }

    func savePretend() async { if pretend { state = .saved } }

    func save(_ ride: FinishedRide) async {
        if pretend { state = .saved; return }
        state = .saving
        // The question can be left unanswered, and then the request never returns. Don't wait on it forever.
        Task { await askOnce() }
        for _ in 0..<30 {
            guard await Self.status(store, HKQuantityType.workoutType()) == .notDetermined else { break }
            try? await Task.sleep(for: .seconds(1))
        }
        guard HKHealthStore.isHealthDataAvailable(),
              await Self.status(store, HKQuantityType.workoutType()) == .sharingAuthorized else {
            state = .notAllowed
            return
        }
        do {
            try await write(ride)
            state = .saved
        } catch {
            Self.log.error("Saving to Health failed: \(error.localizedDescription, privacy: .public)")
            state = .failed
        }
    }

    /// Finds heart rate in Apple Health for rides that have none. iOS does not say whether reading was
    /// refused, so a ride with nothing found is simply left as it is and tried again next time.
    func fill(_ context: ModelContext) async {
        guard !pretend, HKHealthStore.isHealthDataAvailable() else { return }
        for r in (try? context.fetch(FetchDescriptor<Ride>())) ?? [] where r.isMissingHeartRate {
            let found = await savedHeartRate(r)
            guard !found.isEmpty else { continue }
            r.take(r.file.restored(with: found))
            r.inHealth = true
        }
        try? context.save()
    }

    /// Puts rides recorded before the app saved to Health there too, because Health is where a new phone
    /// gets heart rate from.
    func addOlderRides(_ context: ModelContext) async {
        guard !pretend, HKHealthStore.isHealthDataAvailable(),
              await Self.status(store, heartRate) == .sharingAuthorized,
              await Self.status(store, HKQuantityType.workoutType()) == .sharingAuthorized else { return }
        for r in (try? context.fetch(FetchDescriptor<Ride>())) ?? [] where r.inHealth != true && r.samples.count > 60 {
            // A ride saved moments ago may still be on its way.
            guard Date().timeIntervalSince(r.startedAt) > r.riddenSeconds + 600 else { continue }
            if await savedHeartRate(r).isEmpty {
                guard (try? await write(FinishedRide(r))) != nil else { continue }
            }
            r.inHealth = true
        }
        try? context.save()
    }

    private func savedHeartRate(_ r: Ride) async -> [(date: Date, bpm: Int)] {
        let f = r.file, unit = HKUnit.count().unitDivided(by: .minute())
        let end = r.startedAt.addingTimeInterval(f.riddenSeconds + (f.pauseLengths ?? []).reduce(0, +) + 2)
        let mine = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: r.startedAt.addingTimeInterval(-1), end: end),
            NSCompoundPredicate(orPredicateWithSubpredicates: [
                HKQuery.predicateForObjects(from: HKSource.default()),
                HKQuery.predicateForObjects(withMetadataKey: Self.appKey, allowedValues: [Self.appValue])])])
        let q = HKSampleQueryDescriptor(predicates: [.quantitySample(type: heartRate, predicate: mine)], sortDescriptors: [SortDescriptor(\.startDate)])
        return ((try? await q.result(for: store)) ?? []).map { ($0.startDate, Int($0.quantity.doubleValue(for: unit).rounded())) }
    }

    /// Marks what this app wrote. Matching on the app itself could fail if the data came from another phone.
    static let appKey = "FanBikeWorkout", appValue = "ride"

    private func write(_ ride: FinishedRide) async throws {
        let config = HKWorkoutConfiguration()
        config.activityType = .cycling
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: nil)
        try await builder.beginCollection(at: ride.start)
        if !ride.heartRate.isEmpty, await Self.status(store, heartRate) == .sharingAuthorized {
            let unit = HKUnit.count().unitDivided(by: .minute())
            try await builder.addSamples(ride.heartRate.map {
                HKQuantitySample(type: heartRate, quantity: HKQuantity(unit: unit, doubleValue: Double($0.bpm)),
                                 start: $0.date, end: $0.date, metadata: [Self.appKey: Self.appValue])
            })
        }
        let events = ride.pauses.flatMap { p in
            [HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: p.start, duration: 0), metadata: nil),
             HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: p.end, duration: 0), metadata: nil)]
        }
        if !events.isEmpty { try await builder.addWorkoutEvents(events) }
        try await builder.addMetadata([HKMetadataKeyIndoorWorkout: true])
        try await builder.endCollection(at: ride.end)
        guard try await builder.finishWorkout() != nil else { throw CocoaError(.fileWriteUnknown) }
    }
}

/// A ride with real dates, ready for Apple Health.
struct FinishedRide {
    let start: Date
    let end: Date
    let heartRate: [(date: Date, bpm: Int)]
    let pauses: [DateInterval]

    init(_ r: Ride) {
        let f = r.file, start = r.startedAt
        let lengths = f.pauseLengths ?? [], marks = f.pauseMarks
        func date(_ t: Double) -> Date { start.addingTimeInterval(t + zip(marks, lengths).filter { $0.0 < t }.map(\.1).reduce(0, +)) }
        self.start = start
        end = date(f.riddenSeconds)
        let last = end
        heartRate = r.samples.map { (date($0.t), $0.bpm) }.filter { $0.0 <= last }
        pauses = zip(marks, lengths).map { DateInterval(start: date($0), duration: $1) }.filter { $0.end <= last }
    }

    init(clock: RideClock, samples: [HeartSample], riddenSeconds: Double) {
        start = clock.startedAt
        end = clock.date(atActiveSecond: riddenSeconds)
        let last = end
        heartRate = samples.map { (clock.date(atActiveSecond: $0.t), $0.bpm) }.filter { $0.0 <= last }
        pauses = zip(clock.pauseMarks, clock.pauseLengths).map {
            DateInterval(start: clock.date(atActiveSecond: $0), duration: $1)
        }.filter { $0.end <= last }
    }
}
