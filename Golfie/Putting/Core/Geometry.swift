import Foundation

/// Simple 2D vector (Double precision).
struct Vec2: Codable, Equatable {
    var x: Double
    var y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    init(_ p: CGPoint) { x = Double(p.x); y = Double(p.y) }
    var cg: CGPoint { CGPoint(x: x, y: y) }
    static let zero = Vec2(0, 0)

    static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x + b.x, a.y + b.y) }
    static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x - b.x, a.y - b.y) }
    static func * (a: Vec2, s: Double) -> Vec2 { Vec2(a.x * s, a.y * s) }
    static func / (a: Vec2, s: Double) -> Vec2 { Vec2(a.x / s, a.y / s) }
    var length: Double { (x * x + y * y).squareRoot() }
    func dot(_ o: Vec2) -> Double { x * o.x + y * o.y }
    func cross(_ o: Vec2) -> Double { x * o.y - y * o.x }
    var unit: Vec2 { let l = length; return l > 1e-12 ? self / l : .zero }
    func rotated(_ a: Double) -> Vec2 {
        let c = cos(a), s = sin(a)
        return Vec2(x * c - y * s, x * s + y * c)
    }
    func distance(to o: Vec2) -> Double { (self - o).length }
}

let deg = 180.0 / Double.pi
let rad = Double.pi / 180.0

/// 3x3 projective transform. Used to map image pixels onto the mat plane (millimetres).
struct Homography: Codable, Equatable {
    /// Row-major 3x3.
    var m: [Double]

    static let identity = Homography(m: [1, 0, 0, 0, 1, 0, 0, 0, 1])

    func apply(_ p: Vec2) -> Vec2 {
        let w = m[6] * p.x + m[7] * p.y + m[8]
        let x = (m[0] * p.x + m[1] * p.y + m[2]) / w
        let y = (m[3] * p.x + m[4] * p.y + m[5]) / w
        return Vec2(x, y)
    }

    func inverted() -> Homography? {
        let a = m
        let det = a[0] * (a[4] * a[8] - a[5] * a[7]) - a[1] * (a[3] * a[8] - a[5] * a[6]) + a[2] * (a[3] * a[7] - a[4] * a[6])
        guard abs(det) > 1e-30 else { return nil }
        let inv = [
            (a[4] * a[8] - a[5] * a[7]), (a[2] * a[7] - a[1] * a[8]), (a[1] * a[5] - a[2] * a[4]),
            (a[5] * a[6] - a[3] * a[8]), (a[0] * a[8] - a[2] * a[6]), (a[2] * a[3] - a[0] * a[5]),
            (a[3] * a[7] - a[4] * a[6]), (a[1] * a[6] - a[0] * a[7]), (a[0] * a[4] - a[1] * a[3])
        ].map { $0 / det }
        return Homography(m: inv)
    }

    /// Least-squares DLT homography from >= 4 correspondences (src -> dst), with Hartley normalisation.
    static func fit(src: [Vec2], dst: [Vec2]) -> Homography? {
        guard src.count == dst.count, src.count >= 4 else { return nil }
        let (ts, Ts) = normalisation(src)
        let (td, Td) = normalisation(dst)
        let s = src.map { ts.apply($0) }
        let d = dst.map { td.apply($0) }
        // Build normal equations for h (h33 = 1).
        var ata = [Double](repeating: 0, count: 64)
        var atb = [Double](repeating: 0, count: 8)
        func accumulate(_ row: [Double], _ rhs: Double) {
            for i in 0..<8 {
                atb[i] += row[i] * rhs
                for j in 0..<8 { ata[i * 8 + j] += row[i] * row[j] }
            }
        }
        for i in 0..<s.count {
            let x = s[i].x, y = s[i].y, u = d[i].x, v = d[i].y
            accumulate([x, y, 1, 0, 0, 0, -u * x, -u * y], u)
            accumulate([0, 0, 0, x, y, 1, -v * x, -v * y], v)
        }
        guard let h = solveLinear(ata, atb, n: 8) else { return nil }
        let hn = Homography(m: h + [1])
        // Denormalise: H = Td^-1 * Hn * Ts
        guard let tdInv = Td.inverted() else { return nil }
        return tdInv.multiplied(by: hn).multiplied(by: Ts)
    }

    func multiplied(by o: Homography) -> Homography {
        var r = [Double](repeating: 0, count: 9)
        for i in 0..<3 { for j in 0..<3 {
            var sum = 0.0
            for k in 0..<3 { sum += m[i * 3 + k] * o.m[k * 3 + j] }
            r[i * 3 + j] = sum
        } }
        let s = r[8] != 0 ? r[8] : 1
        return Homography(m: r.map { $0 / s })
    }

    private static func normalisation(_ pts: [Vec2]) -> (Homography, Homography) {
        let n = Double(pts.count)
        let cx = pts.reduce(0) { $0 + $1.x } / n
        let cy = pts.reduce(0) { $0 + $1.y } / n
        let meanDist = pts.reduce(0) { $0 + Vec2($1.x - cx, $1.y - cy).length } / n
        let s = meanDist > 1e-12 ? 2.0.squareRoot() / meanDist : 1
        let t = Homography(m: [s, 0, -s * cx, 0, s, -s * cy, 0, 0, 1])
        return (t, t)
    }
}

/// Gaussian elimination with partial pivoting. `a` is row-major n x n.
func solveLinear(_ a: [Double], _ b: [Double], n: Int) -> [Double]? {
    var a = a, b = b
    for col in 0..<n {
        var pivot = col
        for r in col..<n where abs(a[r * n + col]) > abs(a[pivot * n + col]) { pivot = r }
        if abs(a[pivot * n + col]) < 1e-14 { return nil }
        if pivot != col {
            for c in 0..<n { a.swapAt(col * n + c, pivot * n + c) }
            b.swapAt(col, pivot)
        }
        for r in (col + 1)..<max(n, col + 1) where r < n {
            let f = a[r * n + col] / a[col * n + col]
            if f == 0 { continue }
            for c in col..<n { a[r * n + c] -= f * a[col * n + c] }
            b[r] -= f * b[col]
        }
    }
    var x = [Double](repeating: 0, count: n)
    for r in stride(from: n - 1, through: 0, by: -1) {
        var s = b[r]
        for c in (r + 1)..<max(n, r + 1) where c < n { s -= a[r * n + c] * x[c] }
        x[r] = s / a[r * n + r]
    }
    return x
}

/// Angle helpers.
func wrapAngle(_ a: Double) -> Double {
    var a = a
    while a > .pi { a -= 2 * .pi }
    while a < -.pi { a += 2 * .pi }
    return a
}

func median(_ v: [Double]) -> Double {
    guard !v.isEmpty else { return 0 }
    let s = v.sorted()
    return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
}

func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }

func stdDev(_ v: [Double]) -> Double {
    guard v.count > 1 else { return 0 }
    let m = mean(v)
    return (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count - 1)).squareRoot()
}
