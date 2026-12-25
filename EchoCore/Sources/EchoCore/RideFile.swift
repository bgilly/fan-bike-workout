import Foundation

/// One ride as a file as it is copied to iCloud or saved in a backup file. Everything the app knows about the ride is in it, so
/// a new phone can rebuild the history from the files alone.
public struct RideFile: Codable, Equatable, Sendable {
    public var format = 1
    public var startedAt: Date
    public var programID: String
    public var programName: String
    public var plannedSeconds: Int
    public var riddenSeconds: Double
    public var hardSeconds: Int
    public var fitnessBPM: Double?
    public var recoveryPeak: Int?
    public var recoveryEnd: Int?
    public var heldRPM: Int?
    /// The steady pace of this ride's warm-up. Nil means 50, on rides from before it could be changed.
    public var steadyRPM: Int?
    /// Whether heart rate was recorded, so its absence on a new phone can be noticed.
    public var hadHeartRate: Bool?
    public var pauseMarks: [Double]
    /// How long each pause lasted. Needed to put dated heart rate from Apple Health back on the ride's clock.
    public var pauseLengths: [Double]?
    /// The part of a second left out of `startedAt`, so restored heart rate lands exactly where it was.
    public var startFraction: Double?
    public var samples: [HeartSample]

    public init(startedAt: Date, programID: String, programName: String, plannedSeconds: Int, riddenSeconds: Double,
                hardSeconds: Int, fitnessBPM: Double?, recoveryPeak: Int?, recoveryEnd: Int?, heldRPM: Int?, steadyRPM: Int? = nil, hadHeartRate: Bool? = nil,
                pauseMarks: [Double], pauseLengths: [Double]? = nil, samples: [HeartSample]) {
        // Whole seconds, so a ride read back from its file is recognized as the same ride.
        self.startedAt = Date(timeIntervalSince1970: startedAt.timeIntervalSince1970.rounded(.down))
        startFraction = startedAt.timeIntervalSince(self.startedAt)
        self.programID = programID; self.programName = programName
        self.plannedSeconds = plannedSeconds; self.riddenSeconds = riddenSeconds; self.hardSeconds = hardSeconds
        self.fitnessBPM = fitnessBPM; self.recoveryPeak = recoveryPeak; self.recoveryEnd = recoveryEnd
        self.steadyRPM = steadyRPM; self.hadHeartRate = hadHeartRate ?? !samples.isEmpty
        self.heldRPM = heldRPM; self.pauseMarks = pauseMarks; self.pauseLengths = pauseLengths; self.samples = samples
    }

    public var fileName: String { "ride " + Self.stamp(startedAt) + ".json" }

    /// The copy that goes to iCloud. Apple's guideline 5.1.3 bars apps from storing personal health
    /// information there, so heart rate and every number worked out from it stay out.
    public var withoutHeartRate: RideFile {
        var f = self
        f.samples = []; f.fitnessBPM = nil; f.recoveryPeak = nil; f.recoveryEnd = nil
        return f
    }

    /// The same ride with heart rate from Apple Health put back and its readings worked out again.
    public func restored(with dated: [(date: Date, bpm: Int)]) -> RideFile {
        var f = self
        f.samples = RideTimeline(start: startedAt.addingTimeInterval(startFraction ?? 0), pauseMarks: pauseMarks, pauseLengths: pauseLengths ?? []).samples(dated, riddenSeconds: riddenSeconds)
        guard let program = Programs.program(id: programID) else { return f }
        f.fitnessBPM = try? Readings.fitness(program: program, samples: f.samples, pauseMarks: pauseMarks, riddenSeconds: riddenSeconds).get()
        let drop = try? Readings.recovery(program: program, samples: f.samples, pauseMarks: pauseMarks, riddenSeconds: riddenSeconds).get()
        f.recoveryPeak = drop?.peak; f.recoveryEnd = drop?.end
        return f
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }

    public static func decode(_ data: Data) throws -> RideFile {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(RideFile.self, from: data)
    }

    /// UTC, so the name does not change when the person travels.
    static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return f.string(from: date)
    }
}

/// Turns real dates back into seconds on the ride's clock, which stops during pauses.
public struct RideTimeline: Sendable {
    let start: Date, pauseMarks: [Double], pauseLengths: [Double]

    public init(start: Date, pauseMarks: [Double], pauseLengths: [Double]) {
        self.start = start; self.pauseMarks = pauseMarks; self.pauseLengths = pauseLengths
    }

    public func samples(_ dated: [(date: Date, bpm: Int)], riddenSeconds: Double) -> [HeartSample] {
        dated.sorted { $0.date < $1.date }.compactMap { d in
            let real = d.date.timeIntervalSince(start)
            var paused = 0.0
            for (mark, length) in zip(pauseMarks, pauseLengths) where real > mark + paused {
                if real < mark + paused + length { return nil }
                paused += length
            }
            let t = real - paused
            return t >= 0 && t <= riddenSeconds + 1 ? HeartSample(t: t, bpm: d.bpm) : nil
        }
    }
}

/// Everything, heart rate included, in one file the person saves wherever they like.
public struct BackupFile: Codable, Equatable, Sendable {
    public var rides: [RideFile]
    public var notes: [NoteFile]
    public init(rides: [RideFile], notes: [NoteFile]) { self.rides = rides; self.notes = notes }
    public func encoded() throws -> Data {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }
    public static func decode(_ data: Data) throws -> BackupFile {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode(BackupFile.self, from: data)
    }
}

/// A dated note, as a file.
public struct NoteFile: Codable, Equatable, Sendable {
    public var date: Date
    public var note: String
    public init(date: Date, note: String) {
        self.date = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)); self.note = note
    }
    public var fileName: String { "note " + RideFile.stamp(date) + ".json" }
    public func encoded() throws -> Data {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }
    public static func decode(_ data: Data) throws -> NoteFile {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode(NoteFile.self, from: data)
    }
}
