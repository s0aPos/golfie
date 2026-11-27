import XCTest
import SwiftData
@testable import Golfie

@MainActor
final class BackupTests: XCTestCase {
    private var container: ModelContainer!
    private var ctx: ModelContext { container.mainContext }
    private var defaults: UserDefaults!
    private var strokesFile: URL!
    private var savedAccent = ""

    override func setUp() async throws {
        let schema = Schema([Course.self, Round.self, Shot.self, Club.self, SimSession.self, SimShot.self])
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        defaults = UserDefaults(suiteName: "golfie.backup.tests.\(UUID().uuidString)")!
        strokesFile = FileManager.default.temporaryDirectory.appendingPathComponent("strokes-\(UUID().uuidString).json")
        savedAccent = AccentStore.shared.hex
    }

    override func tearDown() async throws {
        AccentStore.shared.set(hex: savedAccent)   // restore() touches the live accent; put it back
        try? FileManager.default.removeItem(at: strokesFile)
    }

    private func seed() throws {
        ctx.insert(Course(name: "Pines", pars: [4, 3], yards: [380, 160], strokeIndexes: [1, 2], teeName: "Blue", apiID: 7))
        let r = Round(courseName: "Pines", pars: [4, 3], yards: [380, 160], date: Date(timeIntervalSince1970: 1_700_000_000))
        r.finished = true
        ctx.insert(r)
        let s1 = Shot(hole: 1, order: 1, par: 4, club: "Driver", startLie: .tee, startDist: 380, endLie: .rough, endDist: 140, penalty: 1, miss: .right)
        let s2 = Shot(hole: 1, order: 2, par: 4, club: "9 Iron", startLie: .rough, startDist: 140, endLie: .green, endDist: 0, holed: true)
        for s in [s1, s2] { ctx.insert(s); s.round = r }
        ctx.insert(Club(name: "Driver", sortOrder: 0))
        ctx.insert(Club(name: "Chipper", sortOrder: 1, enabled: false))
        let sim = SimSession(date: Date(timeIntervalSince1970: 1_700_100_000), source: "Uneekor", fileName: "a.csv")
        ctx.insert(sim)
        let ss = SimShot(ParsedShot(club: "7 Iron", carry: 155.5, offline: -3.2, total: 162, spin: 6800))
        ctx.insert(ss); ss.session = sim
        try ctx.save()

        var m = StrokeMetrics(); m.faceAtImpact = 0.4; m.score = 82
        try JSONEncoder().encode([StrokeRecord(videoFile: "missing.mp4", metrics: m)]).write(to: strokesFile)
        defaults.set("handicap", forKey: BaselineSettings.modeKey)
        defaults.set(12.0, forKey: BaselineSettings.handicapKey)
        defaults.set("clock-drill,tee-gate-driver", forKey: SavedDrills.key)
        defaults.set(["square-face": 2], forKey: PuttingStorage.drillKey)
        defaults.set("FF9F43", forKey: AccentStore.key)
    }

    func testRoundTripRestoresEverything() throws {
        try seed()
        let data = try BackupService.encode(BackupService.make(ctx, defaults: defaults, strokesFile: strokesFile))

        // Wipe, then restore from the encoded bytes.
        for t in [Round.self, SimSession.self, Course.self, Club.self] as [any PersistentModel.Type] { try wipe(t) }
        try ctx.save()
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Shot>()), 0, "deleting rounds cascades to shots")
        try FileManager.default.removeItem(at: strokesFile)
        for k in [BaselineSettings.modeKey, BaselineSettings.handicapKey, SavedDrills.key, PuttingStorage.drillKey] { defaults.removeObject(forKey: k) }

        let backup = try BackupService.decode(data)
        try BackupService.restore(backup, into: ctx, defaults: defaults, strokesFile: strokesFile)

        let courses = try ctx.fetch(FetchDescriptor<Course>())
        XCTAssertEqual(courses.map(\.name), ["Pines"])
        XCTAssertEqual(courses.first?.strokeIndexes, [1, 2])
        XCTAssertEqual(courses.first?.apiID, 7)

        let rounds = try ctx.fetch(FetchDescriptor<Round>())
        XCTAssertEqual(rounds.count, 1)
        let r = try XCTUnwrap(rounds.first)
        XCTAssertTrue(r.finished)
        XCTAssertEqual(r.date, Date(timeIntervalSince1970: 1_700_000_000))
        let shots = r.shotData
        XCTAssertEqual(shots.count, 2)
        XCTAssertEqual(shots[0].penalty, 1)
        XCTAssertEqual(shots[0].miss, .right)
        XCTAssertTrue(shots[1].holed)
        // Strokes gained is identical after the round trip.
        XCTAssertEqual(StrokesGained.evaluate(r, handicap: 0).total,
                       StrokesGained.evaluate(shots, handicap: 0).total, accuracy: 1e-12)

        let clubs = try ctx.fetch(FetchDescriptor<Club>(sortBy: [SortDescriptor(\.sortOrder)]))
        XCTAssertEqual(clubs.map(\.name), ["Driver", "Chipper"])
        XCTAssertEqual(clubs.map(\.enabled), [true, false])

        let sims = try ctx.fetch(FetchDescriptor<SimSession>())
        XCTAssertEqual(sims.first?.shots.first?.carry, 155.5)
        XCTAssertEqual(sims.first?.shots.first?.offline, -3.2)
        XCTAssertEqual(sims.first?.shots.first?.spin, 6800)

        let strokes = try JSONDecoder().decode([StrokeRecord].self, from: Data(contentsOf: strokesFile))
        XCTAssertEqual(strokes.first?.metrics.score, 82)
        XCTAssertNil(strokes.first?.videoFile, "link to a clip that isn't on the phone is dropped")

        XCTAssertEqual(defaults.string(forKey: BaselineSettings.modeKey), "handicap")
        XCTAssertEqual(defaults.double(forKey: BaselineSettings.handicapKey), 12)
        XCTAssertEqual(defaults.string(forKey: SavedDrills.key), "clock-drill,tee-gate-driver")
        XCTAssertEqual(defaults.dictionary(forKey: PuttingStorage.drillKey) as? [String: Int], ["square-face": 2])
        XCTAssertEqual(AccentStore.shared.hex, "FF9F43")
    }

    private func wipe(_ t: any PersistentModel.Type) throws {
        func go<T: PersistentModel>(_ t: T.Type) throws { try BackupService.deleteAll(t, in: ctx) }
        try go(t)
    }

    func testDeleteAllRoundsRemovesTheirShots() throws {
        try seed()
        try BackupService.deleteAll(Round.self, in: ctx)
        try ctx.save()
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Round>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Shot>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Course>()), 1, "courses are kept")
    }

    func testRejectsNonBackupAndFutureVersions() throws {
        XCTAssertThrowsError(try BackupService.decode(Data("{\"hello\":1}".utf8)))
        var b = try BackupService.make(ctx, defaults: defaults, strokesFile: strokesFile)
        b.version = GolfieBackup.currentVersion + 1
        XCTAssertThrowsError(try BackupService.decode(BackupService.encode(b))) { err in
            guard case BackupError.newerVersion = err else { return XCTFail("wrong error \(err)") }
        }
    }

    func testRestoreWithNoClubsReseedsBag() throws {
        let empty = try BackupService.make(ctx, defaults: defaults, strokesFile: strokesFile)
        try BackupService.restore(empty, into: ctx, defaults: defaults, strokesFile: strokesFile)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Club>()), Club.defaultBag.count)
    }

    func testFileName() {
        let d = ISO8601DateFormatter().date(from: "2026-11-27T12:00:00Z")!
        XCTAssertTrue(BackupService.fileName(for: d).hasPrefix("Golfie-Backup-2026-11-2"))
        XCTAssertTrue(BackupService.fileName(for: d).hasSuffix(".json"))
    }
}
