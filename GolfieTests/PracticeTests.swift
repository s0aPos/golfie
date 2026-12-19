import XCTest
import SwiftData
@testable import Golfie

@MainActor
final class PracticeTests: XCTestCase {
    private let cal = Calendar(identifier: .gregorian)
    private func day(_ d: Int, hour: Int = 12) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: hour))! }
    private func memoryContainer() throws -> ModelContainer {
        let schema = Schema(GolfieSchema.models)
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    // MARK: Drill tracking

    func testScoringComesFromDataAndLevels() throws {
        let s = DrillStore.shared
        XCTAssertEqual(s.drill(id: "fairway-finder")?.scoring, .rate(attempts: 14))
        XCTAssertEqual(s.drill(id: "par-18")?.scoring, .score(unit: "strokes", higherIsBetter: false))
        XCTAssertEqual(s.drill(id: "wedge-clock")?.scoring, .done)
        let clock = try XCTUnwrap(s.drill(id: "clock-drill"))
        XCTAssertEqual(clock.scoring(for: .standard), .rate(attempts: 12))
        for d in s.drills { if case .rate(let n) = d.scoring { XCTAssertGreaterThan(n, 0, d.id) } }
    }

    func testRateSummaryAndText() {
        let logs = [DrillLog(drillID: "x", date: day(1), made: 6, attempts: 10, minutes: 10),
                    DrillLog(drillID: "x", date: day(3), made: 9, attempts: 10, minutes: 15),
                    DrillLog(drillID: "x", date: day(5), made: 7, attempts: 10)]
        let s = DrillProgressSummary.make(logs, scoring: .rate(attempts: 10))
        XCTAssertEqual(s.sessions, 3)
        XCTAssertEqual(s.totalMinutes, 25)
        XCTAssertEqual(s.best?.made, 9)
        XCTAssertEqual(s.trend.map(\.1), [60, 90, 70])
        XCTAssertEqual(DrillProgressSummary.resultText(logs[1], .rate(attempts: 10)), "9 / 10 (90%)")
    }

    func testLowerIsBetterAndDone() {
        let logs = [DrillLog(drillID: "par-18", date: day(1), score: 21), DrillLog(drillID: "par-18", date: day(2), score: 17)]
        XCTAssertEqual(DrillProgressSummary.make(logs, scoring: .score(unit: "strokes", higherIsBetter: false)).best?.score, 17)
        let done = DrillProgressSummary.make([DrillLog(drillID: "wedge-clock", date: day(1))], scoring: .done)
        XCTAssertNil(done.best); XCTAssertTrue(done.trend.isEmpty)
    }

    func testLogLevelDefaultsToStandard() {
        XCTAssertEqual(DrillLog(drillID: "x").level, .standard, "logs from before levels read as standard")
        XCTAssertEqual(DrillLog(drillID: "x", level: .harder).level, .harder)
    }

    func testSavedToggleRoundTrip() {
        var raw = SavedDrills.toggle("clock-drill", in: "")
        raw = SavedDrills.toggle("tee-gate-driver", in: raw)
        XCTAssertEqual(SavedDrills.ids(raw), ["clock-drill", "tee-gate-driver"])
        XCTAssertEqual(SavedDrills.ids(SavedDrills.toggle("clock-drill", in: raw)), ["tee-gate-driver"])
    }

    // MARK: Stats and coaching

    func testStatsDontDoubleCountSessionsAndTheirLogs() {
        let now = day(20, hour: 18)
        let s = PracticeStats.make(logs: [(day(20, hour: 9), 10), (day(20, hour: 9), 15), (day(19), 20), (day(18), 5), (day(16), 30), (day(1), 60)],
                                   sessions: [(day(20, hour: 9), 30)], now: now, calendar: cal)
        XCTAssertEqual(s.dayStreak, 3, "gap on the 17th ends the streak")
        XCTAssertEqual(s.minutesThisWeek, 30 + 20 + 5 + 30, "the 20th counts the 30-minute session, not 30 + 25")
        XCTAssertEqual(s.totalMinutes, 145)
        XCTAssertEqual(s.weekly.count, 8)
        XCTAssertEqual(s.weekly.map(\.minutes).reduce(0, +), 145)
    }

    func testStreakSurvivesUntilYouPracticeToday() {
        XCTAssertEqual(PracticeStats.make(logs: [(day(19), 5), (day(18), 5)], sessions: [], now: day(20, hour: 8), calendar: cal).dayStreak, 2)
        XCTAssertEqual(PracticeStats.make(logs: [(day(19), 5)], sessions: [], now: day(22), calendar: cal).dayStreak, 0)
    }

    func testLevelUpAfterTwoStrongSessions() throws {
        let d = try XCTUnwrap(DrillStore.shared.drill(id: "tee-gate-driver"))
        let good = [DrillLog(drillID: d.id, date: day(3), made: 9, attempts: 10, level: .standard),
                    DrillLog(drillID: d.id, date: day(2), made: 8, attempts: 10, level: .standard)]
        XCTAssertEqual(PracticeCoach.readyToLevelUp(d, logs: good), .harder)
        let mixed = [DrillLog(drillID: d.id, date: day(3), made: 9, attempts: 10), DrillLog(drillID: d.id, date: day(2), made: 5, attempts: 10)]
        XCTAssertNil(PracticeCoach.readyToLevelUp(d, logs: mixed))
        XCTAssertNil(PracticeCoach.readyToLevelUp(d, logs: [good[0]]), "needs two sessions")
    }

    func testSuggestedPlanFavoursNeglectedGroups() throws {
        let store = DrillStore.shared
        // Lots of putting and driver lately → suggestion shouldn't be a putting or driver plan.
        let logs = (0..<10).flatMap { i in [DrillLog(drillID: "clock-drill", date: .now.addingTimeInterval(-Double(i) * 3600)),
                                            DrillLog(drillID: "tee-gate-driver", date: .now.addingTimeInterval(-Double(i) * 3600))] }
        let p = try XCTUnwrap(PracticeCoach.suggestedPlan(store: store, logs: logs))
        let groups = Set(p.blocks.compactMap { store.drill(id: $0.drill)?.group })
        XCTAssertFalse(groups.contains(.putting), p.id)
        XCTAssertFalse(groups.contains(.driver), p.id)
    }

    // MARK: Session runner

    func testRunnerTimerAndBlocks() {
        let blocks = [PlanBlock(drill: "a", minutes: 5), PlanBlock(drill: "b", minutes: 10), PlanBlock(drill: "c", minutes: 5)]
        var s = SessionRunState(blocks: blocks)
        let t0 = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(s.remaining(at: t0), 300)
        s.start(t0)
        XCTAssertEqual(s.remaining(at: t0 + 60), 240)
        s.pause(t0 + 60)
        XCTAssertEqual(s.remaining(at: t0 + 600), 240, "paused timer doesn't run")
        s.addMinute()
        XCTAssertEqual(s.remaining(at: t0 + 600), 300)
        s.start(t0 + 600)
        s.markLogged()
        s.complete(t0 + 660)                    // keeps running into the next block
        XCTAssertEqual(s.current?.drill, "b")
        XCTAssertTrue(s.isRunning)
        s.skip(t0 + 700)
        XCTAssertEqual(s.current?.drill, "c")
        s.back(t0 + 700)
        XCTAssertEqual(s.current?.drill, "b")
        s.complete(t0 + 760); s.complete(t0 + 800)
        XCTAssertTrue(s.finished)
        XCTAssertNil(s.current)
        XCTAssertEqual(s.completedCount, 3)
        XCTAssertEqual(s.drillIDsDone, ["a", "b", "c"])
        XCTAssertEqual(s.loggedDrills, [0])
        XCTAssertEqual(s.totalMinutes(at: t0 + 900), 3, "120 s on a + 40 s on b; +1 min never removes time")
    }

    func testRunnerEmptyAndEarlyFinish() {
        XCTAssertTrue(SessionRunState(blocks: []).finished)
        var s = SessionRunState(blocks: [PlanBlock(drill: "a", minutes: 5), PlanBlock(drill: "b", minutes: 5)])
        s.complete(.now); s.finishEarly(.now)
        XCTAssertTrue(s.finished)
        XCTAssertEqual(s.completedCount, 1)
    }

    func testProgramEnrollmentOrder() throws {
        let p = try XCTUnwrap(DrillStore.shared.program(id: "fix-slice"))
        let e = ProgramEnrollment(programID: p.id)
        XCTAssertEqual(e.next(in: p)?.planID, p.weeks[0].sessions[0])
        e.completedKeys = ["w1-s1"]
        XCTAssertEqual(e.next(in: p)?.session, 1)
        e.completedKeys = p.weeks.enumerated().flatMap { w, wk in wk.sessions.indices.map { ProgramEnrollment.key(week: w, session: $0) } }
        XCTAssertNil(e.next(in: p))
        XCTAssertEqual(e.progress(in: p), 1)
    }

    func testCustomPlanRoundTripsBlocks() {
        let c = CustomPlan(name: "Mine", blocks: [PlanBlock(drill: "clock-drill", level: .harder, minutes: 8, note: "fast greens")])
        XCTAssertEqual(c.blocks.first?.level, .harder)
        XCTAssertEqual(c.asPlan.minutes, 8)
        XCTAssertEqual(c.asPlan.blocks.first?.note, "fast greens")
    }

    // MARK: Putting Lab bridge

    func testLibraryPuttingDrillsBecomePuttingLabDrills() throws {
        let s = DrillStore.shared
        let gate = try XCTUnwrap(Drill(library: try XCTUnwrap(s.drill(id: "putting-gate")), level: .standard))
        XCTAssertTrue(gate.consecutive, "in-a-row drill keeps going for a streak")
        XCTAssertEqual(gate.passesNeeded, 20, "streak target comes from the goal: 20 through in a row")
        XCTAssertEqual(gate.maxAttempts, 60)
        XCTAssertEqual(gate.steps[0].criteria.map(\.metric), [.face, .startLine])
        XCTAssertTrue(gate.steps[0].criteria[1].requiresBall)
        let spot = try XCTUnwrap(Drill(library: try XCTUnwrap(s.drill(id: "spot-putt")), level: .standard))
        XCTAssertEqual(spot.maxAttempts, 10)
        let tempo = try XCTUnwrap(Drill(library: try XCTUnwrap(s.drill(id: "eyes-on-hole")), level: .standard))
        XCTAssertTrue(tempo.steps[0].criteria[0].passes(2.0))
        XCTAssertFalse(tempo.steps[0].criteria[0].passes(3.0))
        XCTAssertNil(Drill(library: try XCTUnwrap(s.drill(id: "clock-drill")), level: .standard), "no camera checks, no Putting Lab drill")
        for d in s.drills where d.camera?.mode == .putting { XCTAssertNotNil(Drill(library: d, level: .harder), d.id) }
    }

    // MARK: Backup

    func testBackupV2RoundTrip() throws {
        let container = try memoryContainer()
        let ctx = container.mainContext
        ctx.insert(DrillLog(drillID: "clock-drill", date: day(5), made: 11, attempts: 12, minutes: 10, notes: "left-to-right", level: .harder, source: "camera"))
        ctx.insert(DrillLog(drillID: "par-18", date: day(6), score: 19))
        ctx.insert(PracticeSession(date: day(6), planName: "Short game", planID: "short-game", programID: "short-game-sharpener",
                                   programSessionKey: "w1-s1", minutes: 55, blocksCompleted: 4, blocksTotal: 5, drillIDs: ["brush-drill"]))
        ctx.insert(CustomPlan(name: "Mine", blocks: [PlanBlock(drill: "clock-drill", minutes: 8)]))
        let e = ProgramEnrollment(programID: "fix-slice", startDate: day(1)); e.completedKeys = ["w1-s1"]; ctx.insert(e)
        let sim = SimSession(date: day(2), source: "Uneekor", fileName: "a.csv"); ctx.insert(sim)
        let shot = SimShot(ParsedShot(club: "7 Iron", carry: 155, offline: -3, total: 162, spin: 6800)); ctx.insert(shot); shot.session = sim
        // A clip whose video exists keeps its analysis and drawings; one whose video is gone is skipped.
        let fileName = "test-\(UUID().uuidString).mov"
        try Data("x".utf8).write(to: SwingClip.directory.appendingPathComponent(fileName))
        defer { try? FileManager.default.removeItem(at: SwingClip.directory.appendingPathComponent(fileName)) }
        let clip = SwingClip(fileName: fileName, date: day(4), drillID: "feet-together", view: .downTheLine, notes: "good one")
        clip.drawings = [ClipDrawing(kind: .line, points: [.zero, CGPoint(x: 1, y: 1)])]
        ctx.insert(clip)
        ctx.insert(SwingClip(fileName: "gone.mov", date: day(4)))
        try ctx.save()

        let defaults = UserDefaults(suiteName: "golfie.practice.\(UUID().uuidString)")!
        defaults.set("clock-drill", forKey: SavedDrills.key)
        let strokes = FileManager.default.temporaryDirectory.appendingPathComponent("s-\(UUID().uuidString).json")
        let accent = AccentStore.shared.hex
        defer { AccentStore.shared.set(hex: accent); try? FileManager.default.removeItem(at: strokes) }

        let b = try BackupService.decode(BackupService.encode(BackupService.make(ctx, defaults: defaults, strokesFile: strokes)))
        XCTAssertEqual(b.version, 2)
        XCTAssertTrue(b.summary.contains("2 drill sessions"), b.summary)
        try BackupService.restore(b, into: ctx, defaults: defaults, strokesFile: strokes)

        let logs = try ctx.fetch(FetchDescriptor<DrillLog>(sortBy: [SortDescriptor(\.date)]))
        XCTAssertEqual(logs.count, 2, "restore replaces, doesn't duplicate")
        XCTAssertEqual(logs[0].level, .harder)
        XCTAssertEqual(logs[0].source, "camera")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<PracticeSession>()).first?.programSessionKey, "w1-s1")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<CustomPlan>()).first?.blocks.first?.drill, "clock-drill")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<ProgramEnrollment>()).first?.completedKeys, ["w1-s1"])
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<SimShot>()).count, 1)
        let clips = try ctx.fetch(FetchDescriptor<SwingClip>())
        XCTAssertEqual(clips.count, 1)
        XCTAssertEqual(clips.first?.view, .downTheLine)
        XCTAssertEqual(clips.first?.drawings.count, 1)
        XCTAssertEqual(defaults.string(forKey: SavedDrills.key), "clock-drill")
    }

    func testVersion1BackupStillLoads() throws {
        // A file from when Golfie tracked rounds: extra keys are ignored, missing v2 keys are fine.
        let v1 = """
        {"version":1,"exportedAt":"2026-11-20T10:00:00Z","rounds":[{"courseName":"Pines"}],"courses":[],"clubs":[{"name":"Driver"}],
         "simSessions":[],"puttingStrokes":[],"puttingDrillCompletions":{},
         "prefs":{"savedDrills":"par-18","hideMishits":true,"autoCapture":true,"sensitivity":1},
         "drillLogs":[{"drillID":"par-18","date":"2026-11-19T10:00:00Z","score":18,"notes":""}]}
        """
        let b = try BackupService.decode(Data(v1.utf8))
        XCTAssertEqual(b.drillLogs?.count, 1)
        let container = try memoryContainer(); let ctx = container.mainContext
        let defaults = UserDefaults(suiteName: "golfie.v1.\(UUID().uuidString)")!
        let strokes = FileManager.default.temporaryDirectory.appendingPathComponent("s-\(UUID().uuidString).json")
        let accent = AccentStore.shared.hex
        defer { AccentStore.shared.set(hex: accent); try? FileManager.default.removeItem(at: strokes) }
        try BackupService.restore(b, into: ctx, defaults: defaults, strokesFile: strokes)
        let logs = try ctx.fetch(FetchDescriptor<DrillLog>())
        XCTAssertEqual(logs.first?.score, 18)
        XCTAssertEqual(logs.first?.level, .standard)
    }

    func testRejectsNonBackupAndFutureVersions() throws {
        let container = try memoryContainer(); let ctx = container.mainContext
        XCTAssertThrowsError(try BackupService.decode(Data("{\"hello\":1}".utf8)))
        let strokes = FileManager.default.temporaryDirectory.appendingPathComponent("s-\(UUID().uuidString).json")
        var b = try BackupService.make(ctx, defaults: UserDefaults(suiteName: "golfie.fv.\(UUID().uuidString)")!, strokesFile: strokes)
        b.version = GolfieBackup.currentVersion + 1
        XCTAssertThrowsError(try BackupService.decode(BackupService.encode(b)))
        let d = ISO8601DateFormatter().date(from: "2026-11-27T12:00:00Z")!
        XCTAssertTrue(BackupService.fileName(for: d).hasPrefix("Golfie-Backup-2026-11-2"))
    }

    func testDemoDataLoads() throws {
        let container = try memoryContainer(); let ctx = container.mainContext
        PracticeDemo.load(into: ctx)
        XCTAssertGreaterThan(try ctx.fetchCount(FetchDescriptor<DrillLog>()), 30)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<PracticeSession>()), 20)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<ProgramEnrollment>()), 1)
    }
}
