import XCTest
import SwiftData
@testable import Golfie

@MainActor
final class DrillTrackingTests: XCTestCase {
    private let cal = Calendar(identifier: .gregorian)
    private func day(_ d: Int, hour: Int = 12) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: hour))!
    }

    func testEveryDrillHasScoringThatMatchesItsGoal() {
        for d in GolfDrillCatalog.all {
            if case .rate(let n) = d.scoring { XCTAssertGreaterThan(n, 0, d.id) }
        }
        XCTAssertEqual(DrillScoring.of("fairway-finder"), .rate(attempts: 14))
        XCTAssertEqual(DrillScoring.of("par-18"), .score(unit: "strokes", higherIsBetter: false))
        XCTAssertEqual(DrillScoring.of("circle-drill"), .score(unit: "in a row", higherIsBetter: true))
        XCTAssertEqual(DrillScoring.of("wedge-clock"), .done)
        XCTAssertEqual(DrillScoring.of("tee-gate-driver"), .rate(attempts: 10))
    }

    func testRateSummary() {
        let logs = [DrillLog(drillID: "x", date: day(1), made: 6, attempts: 10, minutes: 10),
                    DrillLog(drillID: "x", date: day(3), made: 9, attempts: 10, minutes: 15),
                    DrillLog(drillID: "x", date: day(5), made: 7, attempts: 10)]
        let s = DrillProgressSummary.make(logs, scoring: .rate(attempts: 10))
        XCTAssertEqual(s.sessions, 3)
        XCTAssertEqual(s.totalMinutes, 25)
        XCTAssertEqual(s.last?.made, 7)
        XCTAssertEqual(s.best?.made, 9)
        XCTAssertEqual(s.trend.map(\.1), [60, 90, 70])
        XCTAssertEqual(DrillProgressSummary.resultText(logs[1], .rate(attempts: 10)), "9 / 10 (90%)")
    }

    func testLowerIsBetterScore() {
        let logs = [DrillLog(drillID: "par-18", date: day(1), score: 21),
                    DrillLog(drillID: "par-18", date: day(2), score: 17),
                    DrillLog(drillID: "par-18", date: day(3), score: 19)]
        let s = DrillProgressSummary.make(logs, scoring: .score(unit: "strokes", higherIsBetter: false))
        XCTAssertEqual(s.best?.score, 17, "best Par 18 is the lowest")
        XCTAssertEqual(DrillProgressSummary.resultText(logs[1], .score(unit: "strokes", higherIsBetter: false)), "17 strokes")
    }

    func testDoneDrillsHaveNoBestOrTrend() {
        let s = DrillProgressSummary.make([DrillLog(drillID: "wedge-clock", date: day(1))], scoring: .done)
        XCTAssertNil(s.best)
        XCTAssertTrue(s.trend.isEmpty)
        XCTAssertEqual(s.sessions, 1)
    }

    func testWeeklyTotalsAndStreak() {
        let now = day(20, hour: 18)
        let logs = [DrillLog(drillID: "a", date: day(20, hour: 9), minutes: 10),
                    DrillLog(drillID: "b", date: day(19), minutes: 20),
                    DrillLog(drillID: "c", date: day(18), minutes: 5),
                    DrillLog(drillID: "d", date: day(16), minutes: 30),   // gap on the 17th breaks the streak
                    DrillLog(drillID: "e", date: day(1), minutes: 60)]    // older than a week
        let s = PracticeSummary.make(logs, now: now, calendar: cal)
        XCTAssertEqual(s.dayStreak, 3)
        XCTAssertEqual(s.sessionsThisWeek, 4)
        XCTAssertEqual(s.minutesThisWeek, 65)
        XCTAssertEqual(s.totalSessions, 5)
    }

    func testStreakSurvivesUntilYouPractiseToday() {
        let logs = [DrillLog(drillID: "a", date: day(19)), DrillLog(drillID: "a", date: day(18))]
        XCTAssertEqual(PracticeSummary.make(logs, now: day(20, hour: 8), calendar: cal).dayStreak, 2)
        XCTAssertEqual(PracticeSummary.make(logs, now: day(22), calendar: cal).dayStreak, 0)
    }

    func testBackupKeepsDrillSessions() throws {
        let schema = Schema(GolfieSchema.models)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let ctx = container.mainContext
        ctx.insert(DrillLog(drillID: "clock-drill", date: day(5), made: 11, attempts: 12, minutes: 10, notes: "left-to-right ones"))
        ctx.insert(DrillLog(drillID: "par-18", date: day(6), score: 19))
        try ctx.save()

        let defaults = UserDefaults(suiteName: "golfie.drilltracking.\(UUID().uuidString)")!
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("s-\(UUID().uuidString).json")
        let accent = AccentStore.shared.hex
        defer { AccentStore.shared.set(hex: accent); try? FileManager.default.removeItem(at: file) }

        let b = try BackupService.decode(BackupService.encode(BackupService.make(ctx, defaults: defaults, strokesFile: file)))
        XCTAssertEqual(b.drillLogs?.count, 2)
        XCTAssertTrue(b.summary.contains("2 drill sessions"))
        try BackupService.restore(b, into: ctx, defaults: defaults, strokesFile: file)

        let logs = try ctx.fetch(FetchDescriptor<DrillLog>(sortBy: [SortDescriptor(\.date)]))
        XCTAssertEqual(logs.count, 2, "restore replaces, doesn't duplicate")
        XCTAssertEqual(logs[0].made, 11)
        XCTAssertEqual(logs[0].notes, "left-to-right ones")
        XCTAssertEqual(logs[1].score, 19)
    }
}
