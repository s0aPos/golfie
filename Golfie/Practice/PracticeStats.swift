import Foundation
import SwiftData

/// Practice totals from drill logs and practice sessions. A session's drills are usually logged too,
/// so each day counts the larger of the two minute totals rather than adding them.
struct PracticeStats: Equatable {
    var minutesThisWeek: Int
    var activitiesThisWeek: Int
    var dayStreak: Int
    var totalMinutes: Int
    var practiceDays: Set<Date>
    /// Minutes per week, oldest first (week starts per the calendar).
    var weekly: [WeekMinutes]

    struct WeekMinutes: Equatable, Identifiable {
        var start: Date
        var minutes: Int
        var id: Date { start }
    }

    static func make(logs: [(Date, Int)], sessions: [(Date, Int)], now: Date = .now,
                     calendar: Calendar = .current, weeks: Int = 8) -> PracticeStats {
        var logMin: [Date: Int] = [:], sesMin: [Date: Int] = [:]
        for (d, m) in logs { logMin[calendar.startOfDay(for: d), default: 0] += m }
        for (d, m) in sessions { sesMin[calendar.startOfDay(for: d), default: 0] += m }
        let days = Set(logMin.keys).union(sesMin.keys)
        let perDay = Dictionary(uniqueKeysWithValues: days.map { ($0, max(logMin[$0] ?? 0, sesMin[$0] ?? 0)) })

        let today = calendar.startOfDay(for: now)
        let weekAgo = calendar.date(byAdding: .day, value: -6, to: today)!
        let thisWeek = perDay.filter { $0.key >= weekAgo && $0.key <= today }
        let activities = (logs + sessions).filter { calendar.startOfDay(for: $0.0) >= weekAgo && $0.0 <= now }.count

        var day = today
        if !days.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        var streak = 0
        while days.contains(day) { streak += 1; day = calendar.date(byAdding: .day, value: -1, to: day)! }

        let thisWeekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today
        let weekly: [WeekMinutes] = (0..<weeks).reversed().map { i in
            let start = calendar.date(byAdding: .weekOfYear, value: -i, to: thisWeekStart)!
            let end = calendar.date(byAdding: .weekOfYear, value: 1, to: start)!
            return WeekMinutes(start: start, minutes: perDay.filter { $0.key >= start && $0.key < end }.values.reduce(0, +))
        }
        return PracticeStats(minutesThisWeek: thisWeek.values.reduce(0, +), activitiesThisWeek: activities,
                             dayStreak: streak, totalMinutes: perDay.values.reduce(0, +), practiceDays: days, weekly: weekly)
    }

    @MainActor static func make(_ logs: [DrillLog], _ sessions: [PracticeSession], now: Date = .now) -> PracticeStats {
        make(logs: logs.map { ($0.date, $0.minutes ?? 0) }, sessions: sessions.map { ($0.date, $0.minutes) }, now: now)
    }
}

/// Suggestions from your history.
enum PracticeCoach {
    /// True when your last two results at this level hit 80% or more (rate drills) — time to step up.
    static func readyToLevelUp(_ drill: GolfDrill, logs: [DrillLog]) -> DrillLevel? {
        let mine = logs.filter { $0.drillID == drill.id }.sorted { $0.date > $1.date }
        guard let latest = mine.first, latest.level != .harder else { return nil }
        guard case .rate = drill.scoring(for: latest.level) else { return nil }
        let same = mine.prefix { $0.level == latest.level }.prefix(2)
        guard same.count == 2, same.allSatisfy({ (DrillProgressSummary.value($0, drill.scoring(for: $0.level)) ?? 0) >= 80 }) else { return nil }
        return latest.level == .easier ? .standard : .harder
    }

    /// The ready-made plan whose drill groups you've practiced least in the last two weeks.
    static func suggestedPlan(store: DrillStore, logs: [DrillLog], now: Date = .now) -> PracticePlan? {
        let cutoff = now.addingTimeInterval(-14 * 86400)
        var counts: [DrillGroup: Int] = [:]
        for l in logs where l.date > cutoff { if let g = store.drill(id: l.drillID)?.group { counts[g, default: 0] += 1 } }
        let candidates = store.plans.filter { $0.minutes <= 60 && !["foundations", "home-session", "range-warmup"].contains($0.id) }
        func neglect(_ p: PracticePlan) -> Double {
            let groups = p.blocks.compactMap { store.drill(id: $0.drill)?.group }
            guard !groups.isEmpty else { return 0 }
            return -Double(groups.map { counts[$0] ?? 0 }.reduce(0, +)) / Double(groups.count)
        }
        // Ties broken by the day so the suggestion changes over time.
        let day = Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 0
        return candidates.enumerated().max { a, b in
            let na = neglect(a.element), nb = neglect(b.element)
            return na != nb ? na < nb : (a.offset + day) % candidates.count < (b.offset + day) % candidates.count
        }?.element
    }
}

/// Sample practice history so the Today and Progress screens can be explored.
enum PracticeDemo {
    @MainActor static func load(into ctx: ModelContext, now: Date = .now) {
        let store = DrillStore.shared
        let cal = Calendar.current
        var rng = SystemRandomNumberGenerator()
        let days = [0, 1, 2, 4, 5, 7, 9, 10, 12, 14, 15, 18, 20, 22, 25, 27, 30, 33, 36, 40]
        let planIDs = ["iron-strike", "short-game", "putting-pressure", "driver-consistency", "wedge-distance", "slice-fix"]
        for (i, d) in days.enumerated() {
            guard let plan = store.plan(id: planIDs[i % planIDs.count]),
                  let date = cal.date(byAdding: .day, value: -d, to: now)?.addingTimeInterval(-Double.random(in: 3600...30000, using: &rng)) else { continue }
            var done: [String] = []
            for (j, b) in plan.blocks.enumerated() where Int.random(in: 0..<10, using: &rng) < 8 {
                guard let drill = store.drill(id: b.drill) else { continue }
                done.append(b.drill)
                let t = date.addingTimeInterval(Double(j) * 600)
                let improve = Double(days.count - i) / Double(days.count) * 0.25      // better over time
                switch drill.scoring(for: b.level) {
                case .rate(let n):
                    let made = min(n, max(0, Int((Double(n) * (0.45 + improve + Double.random(in: -0.1...0.12, using: &rng))).rounded())))
                    ctx.insert(DrillLog(drillID: b.drill, date: t, made: made, attempts: n, minutes: b.minutes, level: b.level))
                case .score(_, let higher):
                    let base = higher ? 6 + improve * 30 : 22 - improve * 12
                    ctx.insert(DrillLog(drillID: b.drill, date: t, score: (base + Double.random(in: -2...2, using: &rng)).rounded(), minutes: b.minutes, level: b.level))
                case .done:
                    ctx.insert(DrillLog(drillID: b.drill, date: t, minutes: b.minutes, level: b.level))
                }
            }
            ctx.insert(PracticeSession(date: date, planName: plan.name, planID: plan.id, minutes: plan.minutes - Int.random(in: 0...8, using: &rng),
                                       blocksCompleted: done.count, blocksTotal: plan.blocks.count, drillIDs: done))
        }
        if (try? ctx.fetchCount(FetchDescriptor<ProgramEnrollment>(predicate: #Predicate { $0.active }))) ?? 0 == 0 {
            let e = ProgramEnrollment(programID: "fix-slice", startDate: cal.date(byAdding: .day, value: -9, to: now)!)
            e.completedKeys = ["w1-s1", "w1-s2", "w2-s1"]
            ctx.insert(e)
        }
        try? ctx.save()
    }
}
