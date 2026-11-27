import Foundation
import SwiftData

/// One practice session of a library drill.
@Model
final class DrillLog {
    var drillID: String
    var date: Date
    var made: Int?          // .rate drills
    var attempts: Int?      // .rate drills
    var score: Double?      // .score drills
    var minutes: Int?
    var notes: String

    init(drillID: String, date: Date = .now, made: Int? = nil, attempts: Int? = nil,
         score: Double? = nil, minutes: Int? = nil, notes: String = "") {
        self.drillID = drillID
        self.date = date
        self.made = made
        self.attempts = attempts
        self.score = score
        self.minutes = minutes
        self.notes = notes
    }
}

/// How a drill is measured.
enum DrillScoring: Hashable {
    /// "Made X of Y". `attempts` is the usual number per session.
    case rate(attempts: Int)
    /// A single number, e.g. a streak or a game score.
    case score(unit: String, higherIsBetter: Bool)
    /// Nothing to count; just record that you did it.
    case done

    static func of(_ drillID: String) -> DrillScoring {
        switch drillID {
        case "fairway-finder": .rate(attempts: 14)
        case "nine-shot": .rate(attempts: 9)
        case "clock-drill": .rate(attempts: 12)
        case "putting-gate", "circle-drill": .score(unit: "in a row", higherIsBetter: true)
        case "lag-ladder": .score(unit: "balls fitted", higherIsBetter: true)
        case "wedge-ladder": .score(unit: "shots before a reset", higherIsBetter: true)
        case "par-18": .score(unit: "strokes", higherIsBetter: false)
        case "wedge-clock", "aim-station", "chest-turn", "three-club", "eyes-on-hole": .done
        default: .rate(attempts: 10)
        }
    }

    var prompt: String {
        switch self {
        case .rate: "How many did you make?"
        case .score(let unit, _): "Score (\(unit))"
        case .done: "Nothing to count for this drill. Just log that you did it."
        }
    }
}

extension GolfDrill {
    var scoring: DrillScoring { DrillScoring.of(id) }
}

/// Results and trends for one drill, computed from its logs.
struct DrillProgressSummary {
    var sessions: Int
    var totalMinutes: Int
    var last: DrillLog?
    var best: DrillLog?
    /// (date, value) oldest first. Value is success % for rate drills, the score for score drills.
    var trend: [(Date, Double)]

    static func make(_ logs: [DrillLog], scoring: DrillScoring) -> DrillProgressSummary {
        let sorted = logs.sorted { $0.date < $1.date }
        let valued = sorted.compactMap { l in value(l, scoring).map { (l, $0) } }
        var best: DrillLog?
        switch scoring {
        case .score(_, let higher):
            best = valued.max { higher ? $0.1 < $1.1 : $0.1 > $1.1 }?.0
        case .rate:
            best = valued.max { $0.1 < $1.1 }?.0
        case .done:
            best = nil
        }
        return DrillProgressSummary(sessions: logs.count,
                                    totalMinutes: logs.reduce(0) { $0 + ($1.minutes ?? 0) },
                                    last: sorted.last, best: best,
                                    trend: valued.map { ($0.0.date, $0.1) })
    }

    static func value(_ l: DrillLog, _ s: DrillScoring) -> Double? {
        switch s {
        case .rate:
            guard let m = l.made, let a = l.attempts, a > 0 else { return nil }
            return Double(m) / Double(a) * 100
        case .score: return l.score
        case .done: return nil
        }
    }

    /// "8 / 10 (80%)", "14 strokes", "Done".
    static func resultText(_ l: DrillLog, _ s: DrillScoring) -> String {
        switch s {
        case .rate:
            guard let m = l.made, let a = l.attempts, a > 0 else { return "—" }
            return "\(m) / \(a) (\(Int((Double(m) / Double(a) * 100).rounded()))%)"
        case .score(let unit, _):
            guard let v = l.score else { return "—" }
            return "\(v.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
        case .done:
            return "Done"
        }
    }
}

/// Practice totals across every drill.
struct PracticeSummary {
    var sessionsThisWeek: Int
    var minutesThisWeek: Int
    var dayStreak: Int
    var totalSessions: Int

    static func make(_ logs: [DrillLog], now: Date = .now, calendar: Calendar = .current) -> PracticeSummary {
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now)!
        let recent = logs.filter { $0.date > weekAgo && $0.date <= now }
        // Consecutive days with practice, ending today (or yesterday, so the streak survives until you practise today).
        let days = Set(logs.map { calendar.startOfDay(for: $0.date) })
        var day = calendar.startOfDay(for: now)
        if !days.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        var streak = 0
        while days.contains(day) {
            streak += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return PracticeSummary(sessionsThisWeek: recent.count,
                               minutesThisWeek: recent.reduce(0) { $0 + ($1.minutes ?? 0) },
                               dayStreak: streak, totalSessions: logs.count)
    }
}
