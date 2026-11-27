import Foundation

/// Expected strokes to hole out from a lie and distance.
///
/// Tour values are approximations of publicly discussed strokes-gained curves
/// (not official ShotLink tables). Handicap baselines scale the "strokes beyond
/// holing out" so higher handicaps expect more strokes from the same spot.
enum ExpectedStrokes {
    typealias Table = [(Double, Double)]

    // Green: distance in feet.
    static let green: Table = [
        (1, 1.00), (2, 1.01), (3, 1.04), (4, 1.13), (5, 1.23), (6, 1.34), (8, 1.50),
        (10, 1.61), (15, 1.78), (20, 1.87), (30, 1.98), (40, 2.06), (50, 2.14),
        (60, 2.21), (90, 2.40), (120, 2.55),
    ]
    // Off-green tables: distance in yards.
    static let tee: Table = [
        (50, 2.75), (80, 2.85), (100, 2.92), (120, 2.99), (140, 2.97), (160, 2.99),
        (180, 3.05), (200, 3.12), (220, 3.17), (240, 3.25), (260, 3.45), (280, 3.65),
        (300, 3.71), (320, 3.78), (340, 3.84), (360, 3.87), (380, 3.88), (400, 3.92),
        (420, 3.97), (440, 4.03), (460, 4.10), (480, 4.20), (500, 4.28), (520, 4.41),
        (540, 4.54), (560, 4.65), (580, 4.75), (600, 4.82),
    ]
    static let fairway: Table = [
        (5, 2.10), (10, 2.18), (20, 2.40), (40, 2.60), (60, 2.70), (80, 2.75),
        (100, 2.80), (120, 2.85), (140, 2.91), (160, 2.98), (180, 3.08), (200, 3.19),
        (220, 3.32), (240, 3.45), (260, 3.58), (280, 3.69), (300, 3.78), (350, 4.00),
        (400, 4.20), (500, 4.60), (600, 4.90),
    ]
    static let rough: Table = [
        (5, 2.30), (10, 2.40), (20, 2.59), (40, 2.78), (60, 2.91), (80, 2.96),
        (100, 3.02), (120, 3.08), (140, 3.15), (160, 3.23), (180, 3.31), (200, 3.42),
        (220, 3.53), (240, 3.64), (260, 3.74), (280, 3.83), (300, 3.90), (400, 4.30),
        (500, 4.70), (600, 5.00),
    ]
    static let sand: Table = [
        (5, 2.40), (10, 2.43), (20, 2.53), (40, 2.82), (60, 3.15), (80, 3.24),
        (100, 3.23), (120, 3.21), (140, 3.22), (160, 3.28), (180, 3.40), (200, 3.55),
        (220, 3.70), (240, 3.84), (260, 3.93), (300, 4.10), (400, 4.50),
    ]
    static let recoveryPenalty = 0.45  // added to rough value

    static func interpolate(_ table: Table, _ x: Double) -> Double {
        guard let first = table.first, let last = table.last else { return 0 }
        if x <= first.0 { return first.1 }
        if x >= last.0 {
            // Extend past the table with the last segment's slope.
            let prev = table[table.count - 2]
            let slope = (last.1 - prev.1) / (last.0 - prev.0)
            return last.1 + slope * (x - last.0)
        }
        for i in 1..<table.count where x <= table[i].0 {
            let (x0, y0) = table[i - 1], (x1, y1) = table[i]
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
        }
        return last.1
    }

    /// Tour-level expected strokes. Distance is feet on the green, yards elsewhere.
    static func tour(_ lie: Lie, _ distance: Double) -> Double {
        if distance <= 0 { return 0 }
        switch lie {
        case .green: return interpolate(green, distance)
        case .tee: return interpolate(tee, distance)
        case .fairway: return interpolate(fairway, distance)
        case .rough: return interpolate(rough, distance)
        case .sand: return interpolate(sand, distance)
        case .recovery: return interpolate(rough, distance) + recoveryPenalty
        }
    }

    /// Baseline-adjusted expected strokes. `handicap` 0 = tour/scratch.
    static func value(_ lie: Lie, _ distance: Double, handicap: Double) -> Double {
        let t = tour(lie, distance)
        guard t > 0, handicap > 0 else { return t }
        let perHcp = lie == .green ? 0.012 : 0.029
        return 1 + (t - 1) * (1 + perHcp * handicap)
    }
}

/// Active strokes-gained baseline, stored in UserDefaults.
enum BaselineSettings {
    static let modeKey = "baselineMode"      // "tour" | "handicap"
    static let handicapKey = "baselineHandicap"

    static var effectiveHandicap: Double {
        let d = UserDefaults.standard
        guard d.string(forKey: modeKey) == "handicap" else { return 0 }
        return d.object(forKey: handicapKey) as? Double ?? 15
    }
    static func label(mode: String, handicap: Double) -> String {
        mode == "handicap" ? "\(Int(handicap)) hcp baseline" : "Tour baseline"
    }
}
