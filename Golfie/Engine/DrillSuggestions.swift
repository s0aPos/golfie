import Foundation

/// Chooses library drills for a strokes-gained leak by looking at *how* the strokes were lost,
/// e.g. which way tee shots miss, or whether putting losses come from short putts or lag speed.
enum DrillSuggestions {
    struct Suggestion: Hashable {
        var reason: String
        var drillIDs: [String]
    }

    static func forCategory(_ c: SGCategory, shots: [ShotSG]) -> Suggestion {
        let mine = shots.filter { $0.category == c }
        switch c {
        case .offTheTee: return offTheTee(mine)
        case .approach: return approach(mine)
        case .aroundGreen: return aroundGreen(mine)
        case .putting: return putting(mine)
        }
    }

    /// Drills for an approach distance band (index into `Insights.approachBuckets`).
    static func forApproachBucket(_ index: Int) -> Suggestion {
        switch index {
        case 0: Suggestion(reason: "Partial wedges are about distance control.", drillIDs: ["wedge-clock", "wedge-ladder", "random-distances"])
        case 1: Suggestion(reason: "Short irons and full wedges: contact and a repeatable length.", drillIDs: ["wedge-clock", "nine-to-three", "towel-behind"])
        case 2: Suggestion(reason: "Mid irons usually leak strokes through strike and start line.", drillIDs: ["towel-behind", "tee-ahead", "stick-gate"])
        default: Suggestion(reason: "Long approaches need a forward low point and a sound transition.", drillIDs: ["line-drill", "tee-ahead", "pump-drill"])
        }
    }

    // MARK: Categories

    private static func offTheTee(_ s: [ShotSG]) -> Suggestion {
        let tee = s.map(\.shot)
        let penalties = tee.filter { $0.penalty > 0 }.count
        let rights = tee.filter { $0.miss == .right }.count
        let lefts = tee.filter { $0.miss == .left }.count
        if !tee.isEmpty, Double(penalties) / Double(tee.count) >= 0.1 {
            return Suggestion(reason: "Penalty strokes off the tee are the biggest cost. Play to a fairway you can hit.",
                              drillIDs: ["fairway-finder", "tee-gate-driver", "feet-together"])
        }
        if rights >= 3, Double(rights) >= 1.5 * Double(lefts) {
            return Suggestion(reason: "Most of your tee misses go right, which points to an out-to-in path or an open face.",
                              drillIDs: ["headcover-outside", "stick-gate", "split-hands"])
        }
        if lefts >= 3, Double(lefts) >= 1.5 * Double(rights) {
            return Suggestion(reason: "Most of your tee misses go left: work on sequencing and staying in posture.",
                              drillIDs: ["step-through", "chair-drill", "tee-gate-driver"])
        }
        return Suggestion(reason: "Misses go both ways, so start with centred strike and balance.",
                          drillIDs: ["tee-gate-driver", "feet-together", "fairway-finder"])
    }

    private static func approach(_ s: [ShotSG]) -> Suggestion {
        let fromFairway = s.filter { $0.shot.startLie != .tee }
        var worst: (Int, Double)?
        for (i, b) in Insights.approachBuckets.enumerated() {
            let inB = fromFairway.filter { b.1.contains($0.shot.startDist) }
            guard inB.count >= 3 else { continue }
            let total = inB.reduce(0) { $0 + $1.value }
            if worst == nil || total < worst!.1 { worst = (i, total) }
        }
        if let w = worst, w.1 < 0 {
            var sug = forApproachBucket(w.0)
            sug.reason = "Most approach strokes are lost from \(Insights.approachBuckets[w.0].0). " + sug.reason
            return sug
        }
        return Suggestion(reason: "Build contact first, then distance control.", drillIDs: ["towel-behind", "wedge-clock", "stick-gate"])
    }

    private static func aroundGreen(_ s: [ShotSG]) -> Suggestion {
        let sand = s.filter { $0.shot.startLie == .sand }
        let other = s.filter { $0.shot.startLie != .sand }
        let sandLoss = sand.reduce(0) { $0 + $1.value }
        let otherLoss = other.reduce(0) { $0 + $1.value }
        if sand.count >= 2, sandLoss < otherLoss {
            return Suggestion(reason: "Bunker shots are costing more than chips. Get out first time, every time.",
                              drillIDs: ["sand-line", "dollar-bill", "bunker-ladder"])
        }
        return Suggestion(reason: "Pick a landing spot and learn how each club rolls out.",
                          drillIDs: ["hoop-landing", "three-club", "par-18"])
    }

    /// Splits putting losses into short (≤ 8 ft), mid (8–20 ft) and lag (> 20 ft) and targets the worst.
    private static func putting(_ s: [ShotSG]) -> Suggestion {
        func loss(_ r: ClosedRange<Double>) -> Double { s.filter { r.contains($0.shot.startDist) }.reduce(0) { $0 + $1.value } }
        let short = loss(0...8), mid = loss(8.000001...20), lag = loss(20.000001...500)
        let worst = min(short, mid, lag)
        if worst == lag, lag < 0 {
            return Suggestion(reason: "Most putting strokes go on long putts. That's speed, which leads to three-putts.",
                              drillIDs: ["lag-ladder", "fringe-drill", "eyes-on-hole"])
        }
        if worst == mid, mid < 0 {
            return Suggestion(reason: "Mid-range putts (8–20 ft) are the leak, so focus on start line and read.",
                              drillIDs: ["spot-putt", "chalk-line", "putting-gate"])
        }
        return Suggestion(reason: "Short putts (inside 8 ft) are where strokes slip away.",
                          drillIDs: ["clock-drill", "circle-drill", "putting-gate"])
    }
}
