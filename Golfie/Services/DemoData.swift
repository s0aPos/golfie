import Foundation
import SwiftData

/// Generates plausible demo rounds so the stats screens can be explored.
enum DemoData {
    @MainActor static func load(into ctx: ModelContext, rounds count: Int = 8) {
        var rng = SystemRandomNumberGenerator()
        let pars = CourseTemplates.par72
        let yards = [395, 410, 172, 528, 362, 441, 188, 377, 545, 402, 356, 158, 512, 430, 388, 201, 415, 560]
        if ((try? ctx.fetchCount(FetchDescriptor<Course>())) ?? 0) == 0 {
            ctx.insert(Course(name: "Demo Pines GC", pars: pars, yards: yards, teeName: "Blue"))
        }
        for r in 0..<count {
            let round = Round(courseName: "Demo Pines GC", pars: pars, yards: yards,
                              date: Calendar.current.date(byAdding: .day, value: -7 * (count - r), to: .now)!)
            round.finished = true
            ctx.insert(round)
            for (i, par) in pars.enumerated() {
                for s in simulateHole(hole: i + 1, par: par, yards: Double(yards[i]), rng: &rng) {
                    ctx.insert(s)
                    s.round = round
                }
            }
        }
        try? ctx.save()
    }

    static func simulateHole(hole: Int, par: Int, yards: Double,
                             rng: inout SystemRandomNumberGenerator) -> [Shot] {
        var shots: [Shot] = []
        var lie: Lie = .tee
        var dist = yards
        func rnd(_ a: Double, _ b: Double) -> Double { Double.random(in: a...b, using: &rng) }

        while shots.count < 10 {
            let order = shots.count + 1
            if lie == .green {
                let makeP = exp(-dist / 8.5)
                if rnd(0, 1) < makeP {
                    shots.append(Shot(hole: hole, order: order, par: par, club: "Putter",
                                      startLie: .green, startDist: dist, endLie: .green, endDist: 0, holed: true))
                    return shots
                }
                let left = max(1, (dist * rnd(0.05, 0.18)).rounded())
                shots.append(Shot(hole: hole, order: order, par: par, club: "Putter",
                                  startLie: .green, startDist: dist, endLie: .green, endDist: left))
                dist = left
                continue
            }
            var endLie: Lie
            var endDist: Double
            var penalty = 0
            var club = "7 Iron"
            var miss: Miss = .none
            if lie == .tee && par >= 4 {
                club = "Driver"
                let carry = rnd(215, 270)
                endDist = max(20, (dist - carry).rounded())
                let p = rnd(0, 1)
                endLie = p < 0.52 ? .fairway : p < 0.86 ? .rough : p < 0.93 ? .sand : .recovery
                if rnd(0, 1) < 0.05 { penalty = 1; endLie = .rough }
                if endLie != .fairway { miss = Bool.random(using: &rng) ? .left : .right }
            } else if dist > 30 {
                club = dist > 200 ? "4 Hybrid" : dist > 170 ? "5 Iron" : dist > 150 ? "7 Iron" : dist > 120 ? "9 Iron" : "PW"
                let greenP = max(0.12, 0.85 - dist / 300) - (lie == .rough ? 0.1 : 0) - (lie == .recovery ? 0.3 : 0)
                if rnd(0, 1) < greenP {
                    endLie = .green
                    endDist = (dist * rnd(0.08, 0.3)).rounded() + 3
                } else if dist > 230 {
                    endLie = .fairway; endDist = (dist - rnd(180, 220)).rounded()
                } else {
                    endLie = rnd(0, 1) < 0.75 ? .rough : .sand
                    endDist = rnd(8, 28).rounded()
                    miss = [.left, .right, .short, .long].randomElement(using: &rng)!
                }
            } else {
                club = lie == .sand ? "SW" : "LW"
                if rnd(0, 1) < 0.88 {
                    endLie = .green; endDist = rnd(2, 18).rounded()
                } else {
                    endLie = .rough; endDist = rnd(3, 10).rounded()
                }
            }
            shots.append(Shot(hole: hole, order: order, par: par, club: club, startLie: lie, startDist: dist,
                              endLie: endLie, endDist: endDist, penalty: penalty, miss: miss))
            lie = endLie
            dist = endDist
        }
        return shots
    }
}
