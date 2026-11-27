import Foundation

struct Insight: Identifiable, Hashable {
    var id = UUID()
    var title: String
    var detail: String
    var value: Double
    /// Library drills that target this leak, and why they were picked.
    var drillReason: String? = nil
    var drillIDs: [String] = []
}

/// Rule-based coaching insights computed locally from strokes-gained history.
enum Insights {
    static let approachBuckets: [(String, ClosedRange<Double>)] = [
        ("30–100 yd", 30.000001...100),
        ("100–150 yd", 100.000001...150),
        ("150–200 yd", 150.000001...200),
        ("200+ yd", 200.000001...1000),
    ]

    /// Per-round average SG by category across rounds.
    static func averages(_ rounds: [RoundSG]) -> [SGCategory: Double] {
        guard !rounds.isEmpty else { return [:] }
        var out: [SGCategory: Double] = [:]
        for c in SGCategory.allCases {
            out[c] = rounds.reduce(0) { $0 + $1.total(c) } / Double(rounds.count)
        }
        return out
    }

    static func biggestLeak(_ rounds: [RoundSG]) -> Insight? {
        let avg = averages(rounds)
        guard let worst = avg.min(by: { $0.value < $1.value }) else { return nil }
        if worst.value >= 0 {
            return Insight(title: "No leaks vs. baseline",
                           detail: "You're gaining strokes in every category. Raise the baseline to find the next gain.",
                           value: worst.value)
        }
        let sug = DrillSuggestions.forCategory(worst.key, shots: rounds.flatMap(\.shots))
        return Insight(title: "\(worst.key.label) is your biggest leak",
                       detail: "Losing \(String(format: "%.2f", -worst.value)) strokes per round vs. baseline. \(tip(worst.key))",
                       value: worst.value, drillReason: sug.reason, drillIDs: sug.drillIDs)
    }

    static func worstApproachBucket(_ rounds: [RoundSG]) -> Insight? {
        guard !rounds.isEmpty else { return nil }
        let approach = rounds.flatMap(\.shots).filter { $0.category == .approach && $0.shot.startLie != .tee }
        var worst: (String, Double, Int, Int)?
        for (i, (label, range)) in approachBuckets.enumerated() {
            let inBucket = approach.filter { range.contains($0.shot.startDist) }
            guard inBucket.count >= 3 else { continue }
            let perRound = inBucket.reduce(0) { $0 + $1.value } / Double(rounds.count)
            if worst == nil || perRound < worst!.1 { worst = (label, perRound, inBucket.count, i) }
        }
        guard let w = worst, w.1 < 0 else { return nil }
        let sug = DrillSuggestions.forApproachBucket(w.3)
        return Insight(title: "Approach from \(w.0)",
                       detail: "Costing \(String(format: "%.2f", -w.1)) strokes per round across \(w.2) shots.",
                       value: w.1, drillReason: sug.reason, drillIDs: sug.drillIDs)
    }

    /// All insights, with no drill suggested twice across cards.
    static func all(_ rounds: [RoundSG]) -> [Insight] {
        var shown = Set<String>()
        return [biggestLeak(rounds), worstApproachBucket(rounds)].compactMap { $0 }.map { ins in
            var i = ins
            i.drillIDs = i.drillIDs.filter { shown.insert($0).inserted }
            if i.drillIDs.isEmpty { i.drillReason = nil }
            return i
        }
    }

    static func tip(_ c: SGCategory) -> String {
        switch c {
        case .offTheTee: "Prioritise keeping the ball in play; penalties and recovery shots are expensive."
        case .approach: "Work on distance control with your scoring clubs."
        case .aroundGreen: "Short-game reps: aim to land every chip inside 6 ft."
        case .putting: "Lag putting and 3–6 ft makes usually move this number most."
        }
    }
}
