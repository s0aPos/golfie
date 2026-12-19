import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Everything Golfie stores, as one portable JSON file.
/// Videos (putting clips and swing clips) are not included; their analysis and notes are.
/// Version 1 files (from when Golfie tracked rounds) still load: their round and course data is ignored.
struct GolfieBackup: Codable {
    static let currentVersion = 2

    struct SimShotDTO: Codable {
        var club: String; var carry: Double; var offline: Double; var total: Double?
        var ballSpeed: Double?; var clubSpeed: Double?; var launch: Double?; var spin: Double?; var peak: Double?
    }
    struct SimSessionDTO: Codable {
        var date: Date; var source: String; var fileName: String; var importedAt: Date; var shots: [SimShotDTO]
    }
    struct DrillLogDTO: Codable {
        var drillID: String; var date: Date; var made: Int?; var attempts: Int?; var score: Double?
        var minutes: Int?; var notes: String; var level: String?; var source: String?
    }
    struct SessionDTO: Codable {
        var date: Date; var planName: String; var planID: String?; var programID: String?; var programSessionKey: String?
        var minutes: Int; var blocksCompleted: Int; var blocksTotal: Int; var drillIDs: [String]; var notes: String
    }
    struct CustomPlanDTO: Codable { var name: String; var createdAt: Date; var blocks: [PlanBlock] }
    struct EnrollmentDTO: Codable { var programID: String; var startDate: Date; var completedKeys: [String]; var active: Bool }
    struct ClipDTO: Codable {
        var fileName: String; var date: Date; var drillID: String?; var view: String; var notes: String
        var duration: Double; var fps: Double; var swings: Data?; var drawings: Data?
    }
    /// App preferences kept in UserDefaults.
    struct Prefs: Codable {
        var accentHex: String?; var savedDrills: String?; var hideMishits: Bool?; var autoCapture: Bool?; var sensitivity: Int?
    }

    var version: Int
    var exportedAt: Date
    var simSessions: [SimSessionDTO]
    var puttingStrokes: [StrokeRecord]
    var puttingSettings: AppSettings?
    var puttingDrillCompletions: [String: Int]
    var prefs: Prefs
    var drillLogs: [DrillLogDTO]?
    var practiceSessions: [SessionDTO]?
    var customPlans: [CustomPlanDTO]?
    var enrollments: [EnrollmentDTO]?
    var clips: [ClipDTO]?

    var summary: String {
        func n(_ c: Int, _ word: String) -> String { "\(c) \(word)\(c == 1 ? "" : "s")" }
        return [n(drillLogs?.count ?? 0, "drill session"),
                n(practiceSessions?.count ?? 0, "practice session"),
                n(customPlans?.count ?? 0, "plan"),
                n(simSessions.count, "sim session"),
                n(puttingStrokes.count, "putting stroke")].joined(separator: ", ")
    }
}

enum BackupError: LocalizedError {
    case unreadable, newerVersion(Int)
    var errorDescription: String? {
        switch self {
        case .unreadable: "That file isn't a Golfie backup."
        case .newerVersion(let v): "This backup was made by a newer version of Golfie (format \(v)). Update the app first."
        }
    }
}

enum BackupService {
    static let lastBackupKey = "backup.lastExportedAt"

    // MARK: Export

    @MainActor static func make(_ ctx: ModelContext, defaults: UserDefaults = .standard,
                                strokesFile: URL = PuttingStorage.strokesFile) throws -> GolfieBackup {
        let sims = try ctx.fetch(FetchDescriptor<SimSession>(sortBy: [SortDescriptor(\.date)]))
        let logs = try ctx.fetch(FetchDescriptor<DrillLog>(sortBy: [SortDescriptor(\.date)]))
        let sessions = try ctx.fetch(FetchDescriptor<PracticeSession>(sortBy: [SortDescriptor(\.date)]))
        let plans = try ctx.fetch(FetchDescriptor<CustomPlan>(sortBy: [SortDescriptor(\.createdAt)]))
        let enrollments = try ctx.fetch(FetchDescriptor<ProgramEnrollment>(sortBy: [SortDescriptor(\.startDate)]))
        let clips = try ctx.fetch(FetchDescriptor<SwingClip>(sortBy: [SortDescriptor(\.date)]))

        let strokes = (try? Data(contentsOf: strokesFile)).flatMap { try? JSONDecoder().decode([StrokeRecord].self, from: $0) } ?? []
        let puttSettings = defaults.data(forKey: PuttingStorage.settingsKey).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) }

        return GolfieBackup(
            version: GolfieBackup.currentVersion,
            exportedAt: .now,
            simSessions: sims.map { s in
                .init(date: s.date, source: s.source, fileName: s.fileName, importedAt: s.importedAt,
                      shots: s.shots.map { .init(club: $0.club, carry: $0.carry, offline: $0.offline, total: $0.total, ballSpeed: $0.ballSpeed,
                                                 clubSpeed: $0.clubSpeed, launch: $0.launch, spin: $0.spin, peak: $0.peak) })
            },
            puttingStrokes: strokes,
            puttingSettings: puttSettings,
            puttingDrillCompletions: (defaults.dictionary(forKey: PuttingStorage.drillKey) as? [String: Int]) ?? [:],
            prefs: .init(accentHex: defaults.string(forKey: AccentStore.key),
                         savedDrills: defaults.string(forKey: SavedDrills.key),
                         hideMishits: defaults.object(forKey: "sim.hideMishits") as? Bool,
                         autoCapture: defaults.object(forKey: "puttlab.autoCapture") as? Bool,
                         sensitivity: defaults.object(forKey: "puttlab.sensitivity") as? Int),
            drillLogs: logs.map { .init(drillID: $0.drillID, date: $0.date, made: $0.made, attempts: $0.attempts,
                                        score: $0.score, minutes: $0.minutes, notes: $0.notes, level: $0.levelRaw, source: $0.source) },
            practiceSessions: sessions.map { .init(date: $0.date, planName: $0.planName, planID: $0.planID, programID: $0.programID,
                                                   programSessionKey: $0.programSessionKey, minutes: $0.minutes,
                                                   blocksCompleted: $0.blocksCompleted, blocksTotal: $0.blocksTotal,
                                                   drillIDs: $0.drillIDs, notes: $0.notes) },
            customPlans: plans.map { .init(name: $0.name, createdAt: $0.createdAt, blocks: $0.blocks) },
            enrollments: enrollments.map { .init(programID: $0.programID, startDate: $0.startDate,
                                                 completedKeys: $0.completedKeys, active: $0.active) },
            clips: clips.map { .init(fileName: $0.fileName, date: $0.date, drillID: $0.drillID, view: $0.viewRaw,
                                     notes: $0.notes, duration: $0.duration, fps: $0.fps,
                                     swings: $0.swingsData, drawings: $0.drawingsData) })
    }

    static func encode(_ b: GolfieBackup) throws -> Data {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(b)
    }

    static func decode(_ data: Data) throws -> GolfieBackup {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let b = try? dec.decode(GolfieBackup.self, from: data) else { throw BackupError.unreadable }
        guard b.version <= GolfieBackup.currentVersion else { throw BackupError.newerVersion(b.version) }
        return b
    }

    static func fileName(for date: Date = .now) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return "Golfie-Backup-\(f.string(from: date)).json"
    }

    // MARK: Restore

    /// Deletes every object of a type one by one. SwiftData's batch `delete(model:)` fails on
    /// models with relationships (e.g. sessions with shots), so this is the reliable way.
    @MainActor static func deleteAll<T: PersistentModel>(_ type: T.Type, in ctx: ModelContext) throws {
        for obj in try ctx.fetch(FetchDescriptor<T>()) { ctx.delete(obj) }
    }

    /// Replaces ALL app data with the backup's contents. Swing clip videos already on the phone are kept;
    /// clip entries whose video isn't on this phone are skipped.
    @MainActor static func restore(_ b: GolfieBackup, into ctx: ModelContext, defaults: UserDefaults = .standard,
                                   strokesFile: URL = PuttingStorage.strokesFile) throws {
        try deleteAll(SimSession.self, in: ctx)
        try deleteAll(SimShot.self, in: ctx)
        try deleteAll(DrillLog.self, in: ctx)
        try deleteAll(PracticeSession.self, in: ctx)
        try deleteAll(CustomPlan.self, in: ctx)
        try deleteAll(ProgramEnrollment.self, in: ctx)
        try deleteAll(SwingClip.self, in: ctx)
        try ctx.save()

        for s in b.simSessions {
            let session = SimSession(date: s.date, source: s.source, fileName: s.fileName)
            session.importedAt = s.importedAt
            ctx.insert(session)
            for p in s.shots {
                let shot = SimShot(ParsedShot(club: p.club, carry: p.carry, offline: p.offline, total: p.total, ballSpeed: p.ballSpeed,
                                              clubSpeed: p.clubSpeed, launch: p.launch, spin: p.spin, peak: p.peak))
                ctx.insert(shot)
                shot.session = session
            }
        }
        for l in b.drillLogs ?? [] {
            ctx.insert(DrillLog(drillID: l.drillID, date: l.date, made: l.made, attempts: l.attempts,
                                score: l.score, minutes: l.minutes, notes: l.notes,
                                level: l.level.flatMap(DrillLevel.init(rawValue:)), source: l.source))
        }
        for s in b.practiceSessions ?? [] {
            ctx.insert(PracticeSession(date: s.date, planName: s.planName, planID: s.planID, programID: s.programID,
                                       programSessionKey: s.programSessionKey, minutes: s.minutes,
                                       blocksCompleted: s.blocksCompleted, blocksTotal: s.blocksTotal,
                                       drillIDs: s.drillIDs, notes: s.notes))
        }
        for p in b.customPlans ?? [] { ctx.insert(CustomPlan(name: p.name, blocks: p.blocks, createdAt: p.createdAt)) }
        for e in b.enrollments ?? [] {
            let en = ProgramEnrollment(programID: e.programID, startDate: e.startDate)
            en.completedKeys = e.completedKeys
            en.active = e.active
            ctx.insert(en)
        }
        for c in b.clips ?? [] {
            let clip = SwingClip(fileName: c.fileName, date: c.date, drillID: c.drillID,
                                 view: CameraView(rawValue: c.view) ?? .faceOn, notes: c.notes, duration: c.duration, fps: c.fps)
            clip.swingsData = c.swings
            clip.drawingsData = c.drawings
            if FileManager.default.fileExists(atPath: clip.url.path) { ctx.insert(clip) }
        }
        try ctx.save()

        // Putting data: drop video links whose clip isn't on this phone.
        let strokes = b.puttingStrokes.map { r -> StrokeRecord in
            var r = r
            if let u = r.videoURL, !FileManager.default.fileExists(atPath: u.path) { r.videoFile = nil }
            return r
        }
        try JSONEncoder().encode(strokes).write(to: strokesFile, options: .atomic)
        if let s = b.puttingSettings, let d = try? JSONEncoder().encode(s) { defaults.set(d, forKey: PuttingStorage.settingsKey) }
        else { defaults.removeObject(forKey: PuttingStorage.settingsKey) }
        defaults.set(b.puttingDrillCompletions, forKey: PuttingStorage.drillKey)

        let p = b.prefs
        func put(_ v: Any?, _ k: String) { if let v { defaults.set(v, forKey: k) } else { defaults.removeObject(forKey: k) } }
        put(p.savedDrills, SavedDrills.key)
        put(p.hideMishits, "sim.hideMishits")
        put(p.autoCapture, "puttlab.autoCapture")
        put(p.sensitivity, "puttlab.sensitivity")
        AccentStore.shared.set(hex: p.accentHex ?? AccentStore.defaultHex)
    }
}

/// Lets `.fileExporter` write the backup JSON.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
