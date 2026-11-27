import Foundation

struct DispersionPoint: Hashable {
    var offline: Double   // yards, + = right
    var carry: Double     // yards
    var total: Double? = nil
}

/// Shot-pattern statistics for one club: averages, spread, and the dispersion ellipse.
struct DispersionStats {
    var n: Int
    var meanCarry: Double
    var meanOffline: Double
    var meanTotal: Double?
    var sdCarry: Double
    var sdOffline: Double
    var covariance: Double

    /// 95% left-to-right and short-to-long spread (±1.96σ).
    var width95: Double { 2 * 1.96 * sdOffline }
    var depth95: Double { 2 * 1.96 * sdCarry }

    /// Scale for a 2-D ellipse holding ~95% of shots (√χ²₂,₀.₉₅).
    static let k95 = 2.4477
    /// Scale for ~68% of shots (√χ²₂,₀.₆₈).
    static let k68 = 1.5096

    /// Ellipse outline (offline, carry) from the covariance matrix.
    func ellipse(k: Double, segments: Int = 72) -> [DispersionPoint] {
        let a = sdOffline * sdOffline, c = sdCarry * sdCarry, b = covariance
        let mid = (a + c) / 2, diff = sqrt(((a - c) / 2) * ((a - c) / 2) + b * b)
        let l1 = max(mid + diff, 0), l2 = max(mid - diff, 0)
        let theta = 0.5 * atan2(2 * b, a - c)
        let (r1, r2) = (k * sqrt(l1), k * sqrt(l2))
        return (0...segments).map { i in
            let t = Double(i) / Double(segments) * 2 * .pi
            let x = r1 * cos(t), y = r2 * sin(t)
            return DispersionPoint(offline: meanOffline + x * cos(theta) - y * sin(theta),
                                   carry: meanCarry + x * sin(theta) + y * cos(theta))
        }
    }

    /// Bias left/right as words, e.g. "4.2 yd right".
    var biasText: String {
        abs(meanOffline) < 0.5 ? "On line" : String(format: "%.1f yd %@", abs(meanOffline), meanOffline > 0 ? "right" : "left")
    }
}

enum Dispersion {
    /// Below this many shots a spread estimate is too noisy to draw or quote.
    static let minShotsForPattern = 5

    static func stats(_ pts: [DispersionPoint]) -> DispersionStats? {
        guard pts.count >= 2 else { return nil }
        let n = Double(pts.count)
        let mx = pts.reduce(0) { $0 + $1.offline } / n
        let my = pts.reduce(0) { $0 + $1.carry } / n
        var sxx = 0.0, syy = 0.0, sxy = 0.0
        for p in pts {
            sxx += (p.offline - mx) * (p.offline - mx)
            syy += (p.carry - my) * (p.carry - my)
            sxy += (p.offline - mx) * (p.carry - my)
        }
        let totals = pts.compactMap(\.total)
        return DispersionStats(n: pts.count, meanCarry: my, meanOffline: mx,
                               meanTotal: totals.isEmpty ? nil : totals.reduce(0, +) / Double(totals.count),
                               sdCarry: sqrt(syy / (n - 1)), sdOffline: sqrt(sxx / (n - 1)),
                               covariance: sxy / (n - 1))
    }

    /// Drops mishits: shots carrying less than 75% of the club's median carry (tops, chunks, shanks).
    static func withoutMishits(_ pts: [DispersionPoint]) -> [DispersionPoint] {
        guard pts.count >= 4 else { return pts }
        let sorted = pts.map(\.carry).sorted()
        let median = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
        return pts.filter { $0.carry >= 0.75 * median }
    }
}
