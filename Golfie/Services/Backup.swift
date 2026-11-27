import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Everything Golfie stores, as one portable JSON file.
/// Putting videos are not included (they're large); their analysis results are.
struct GolfieBackup: Codable {
    static let currentVersion = 1

    struct CourseDTO: Codable {
        var name: String; var createdAt: Date; var pars: [Int]; var yards: [Int]; var strokeIndexes: [Int]
        var teeName: String?; var apiID: Int?; var apiCourseID: String?; var latitude: Double?; var longitude: Double?
        // Added for full API data; absent in older backups.
        var clubName: String?; var courseName: String?; var address: String?; var city: String?
        var state: String?; var country: String?; var teeGender: String?
        var tees: [SavedTee]?; var apiRawJSON: Data?
    }
    struct ShotDTO: Codable {
        var hole: Int; var order: Int; var par: Int; var club: String
        var startLie: String; var startDist: Double; var endLie: String; var endDist: Double
        var penalty: Int; var miss: String; var holed: Bool
    }
    struct RoundDTO: Codable {
        var date: Date; var courseName: String; var pars: [Int]; var yards: [Int]; var finished: Bool; var notes: String
        var shots: [ShotDTO]
        var teeName: String?
    }
    struct ClubDTO: Codable { var name: String; var sortOrder: Int; var enabled: Bool }
    struct SimShotDTO: Codable {
        var club: String; var carry: Double; var offline: Double; var total: Double?
        var ballSpeed: Double?; var clubSpeed: Double?; var launch: Double?; var spin: Double?; var peak: Double?
    }
    struct SimSessionDTO: Codable {
        var date: Date; var source: String; var fileName: String; var importedAt: Date; var shots: [SimShotDTO]
    }
    struct DrillLogDTO: Codable {
        var drillID: String; var date: Date; var made: Int?; var attempts: Int?; var score: Double?
        var minutes: Int?; var notes: String
    }
    /// App preferences kept in UserDefaults.
    struct Prefs: Codable {
        var baselineMode: String?; var baselineHandicap: Double?; var accentHex: String?
        var savedDrills: String?; var hideMishits: Bool?; var autoCapture: Bool?; var sensitivity: Int?
    }

    var version: Int
    var exportedAt: Date
    var courses: [CourseDTO]
    var rounds: [RoundDTO]
    var clubs: [ClubDTO]
    var simSessions: [SimSessionDTO]
    var puttingStrokes: [StrokeRecord]
    var puttingSettings: AppSettings?
    var puttingDrillCompletions: [String: Int]
    var prefs: Prefs
    /// Drill practice sessions (absent in older backups).
    var drillLogs: [DrillLogDTO]?

    var summary: String {
        let parts = ["\(rounds.count) round\(rounds.count == 1 ? "" : "s")",
                     "\(courses.count) course\(courses.count == 1 ? "" : "s")",
                     "\(simSessions.count) sim session\(simSessions.count == 1 ? "" : "s")",
                     "\(puttingStrokes.count) putting stroke\(puttingStrokes.count == 1 ? "" : "s")",
                     "\(drillLogs?.count ?? 0) drill session\((drillLogs?.count ?? 0) == 1 ? "" : "s")"]
        return parts.joined(separator: ", ")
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
        let courses = try ctx.fetch(FetchDescriptor<Course>(sortBy: [SortDescriptor(\.createdAt)]))
        let rounds = try ctx.fetch(FetchDescriptor<Round>(sortBy: [SortDescriptor(\.date)]))
        let clubs = try ctx.fetch(FetchDescriptor<Club>(sortBy: [SortDescriptor(\.sortOrder)]))
        let sims = try ctx.fetch(FetchDescriptor<SimSession>(sortBy: [SortDescriptor(\.date)]))
        let drillLogs = try ctx.fetch(FetchDescriptor<DrillLog>(sortBy: [SortDescriptor(\.date)]))

        let strokes = (try? Data(contentsOf: strokesFile)).flatMap { try? JSONDecoder().decode([StrokeRecord].self, from: $0) } ?? []
        let puttSettings = defaults.data(forKey: PuttingStorage.settingsKey).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) }

        return GolfieBackup(
            version: GolfieBackup.currentVersion,
            exportedAt: .now,
            courses: courses.map { .init(name: $0.name, createdAt: $0.createdAt, pars: $0.pars, yards: $0.yards, strokeIndexes: $0.strokeIndexes,
                                         teeName: $0.teeName, apiID: $0.apiID, apiCourseID: $0.apiCourseID, latitude: $0.latitude, longitude: $0.longitude,
                                         clubName: $0.clubName, courseName: $0.courseName, address: $0.address, city: $0.city,
                                         state: $0.state, country: $0.country, teeGender: $0.teeGender,
                                         tees: $0.tees.isEmpty ? nil : $0.tees, apiRawJSON: $0.apiRawJSON) },
            rounds: rounds.map { r in
                .init(date: r.date, courseName: r.courseName, pars: r.pars, yards: r.yards, finished: r.finished, notes: r.notes,
                      shots: r.shots.sorted { ($0.hole, $0.order) < ($1.hole, $1.order) }.map {
                          .init(hole: $0.hole, order: $0.order, par: $0.par, club: $0.club, startLie: $0.startLieRaw, startDist: $0.startDist,
                                endLie: $0.endLieRaw, endDist: $0.endDist, penalty: $0.penalty, miss: $0.missRaw, holed: $0.holed)
                      }, teeName: r.teeName)
            },
            clubs: clubs.map { .init(name: $0.name, sortOrder: $0.sortOrder, enabled: $0.enabled) },
            simSessions: sims.map { s in
                .init(date: s.date, source: s.source, fileName: s.fileName, importedAt: s.importedAt,
                      shots: s.shots.map { .init(club: $0.club, carry: $0.carry, offline: $0.offline, total: $0.total, ballSpeed: $0.ballSpeed,
                                                 clubSpeed: $0.clubSpeed, launch: $0.launch, spin: $0.spin, peak: $0.peak) })
            },
            puttingStrokes: strokes,
            puttingSettings: puttSettings,
            puttingDrillCompletions: (defaults.dictionary(forKey: PuttingStorage.drillKey) as? [String: Int]) ?? [:],
            prefs: .init(baselineMode: defaults.string(forKey: BaselineSettings.modeKey),
                         baselineHandicap: defaults.object(forKey: BaselineSettings.handicapKey) as? Double,
                         accentHex: defaults.string(forKey: AccentStore.key),
                         savedDrills: defaults.string(forKey: SavedDrills.key),
                         hideMishits: defaults.object(forKey: "sim.hideMishits") as? Bool,
                         autoCapture: defaults.object(forKey: "puttlab.autoCapture") as? Bool,
                         sensitivity: defaults.object(forKey: "puttlab.sensitivity") as? Int),
            drillLogs: drillLogs.map { .init(drillID: $0.drillID, date: $0.date, made: $0.made, attempts: $0.attempts,
                                             score: $0.score, minutes: $0.minutes, notes: $0.notes) })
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
    /// models with relationships (e.g. rounds with shots), so this is the reliable way.
    @MainActor static func deleteAll<T: PersistentModel>(_ type: T.Type, in ctx: ModelContext) throws {
        for obj in try ctx.fetch(FetchDescriptor<T>()) { ctx.delete(obj) }
    }

    /// Replaces ALL app data with the backup's contents.
    @MainActor static func restore(_ b: GolfieBackup, into ctx: ModelContext, defaults: UserDefaults = .standard,
                                   strokesFile: URL = PuttingStorage.strokesFile) throws {
        // Parents first; their cascade rules remove shots. Then sweep any orphans.
        try deleteAll(Round.self, in: ctx)
        try deleteAll(SimSession.self, in: ctx)
        try deleteAll(Shot.self, in: ctx)
        try deleteAll(SimShot.self, in: ctx)
        try deleteAll(Course.self, in: ctx)
        try deleteAll(Club.self, in: ctx)
        try deleteAll(DrillLog.self, in: ctx)
        try ctx.save()

        for c in b.courses {
            let course = Course(name: c.name, pars: c.pars, yards: c.yards, strokeIndexes: c.strokeIndexes, teeName: c.teeName, apiCourseID: c.apiCourseID)
            course.createdAt = c.createdAt
            course.latitude = c.latitude
            course.longitude = c.longitude
            course.clubName = c.clubName; course.courseName = c.courseName
            course.address = c.address; course.city = c.city; course.state = c.state; course.country = c.country
            course.teeGender = c.teeGender
            course.tees = c.tees ?? []
            course.apiRawJSON = c.apiRawJSON
            ctx.insert(course)
        }
        for r in b.rounds {
            let round = Round(courseName: r.courseName, pars: r.pars, yards: r.yards, date: r.date)
            round.finished = r.finished
            round.notes = r.notes
            round.teeName = r.teeName
            ctx.insert(round)
            for s in r.shots {
                let shot = Shot(hole: s.hole, order: s.order, par: s.par, club: s.club,
                                startLie: Lie(rawValue: s.startLie) ?? .fairway, startDist: s.startDist,
                                endLie: Lie(rawValue: s.endLie) ?? .fairway, endDist: s.endDist,
                                penalty: s.penalty, miss: Miss(rawValue: s.miss) ?? .none, holed: s.holed)
                ctx.insert(shot)
                shot.round = round
            }
        }
        for c in b.clubs { ctx.insert(Club(name: c.name, sortOrder: c.sortOrder, enabled: c.enabled)) }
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
                                score: l.score, minutes: l.minutes, notes: l.notes))
        }
        try ctx.save()
        if b.clubs.isEmpty { Seed.ensureBag(ctx) }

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
        put(p.baselineMode, BaselineSettings.modeKey)
        put(p.baselineHandicap, BaselineSettings.handicapKey)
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
