import Foundation
import SwiftData

/// Plausible demo sim sessions (tightening slightly over time) for exploring the dispersion screens.
enum SimDemo {
    private struct Profile { var club: String; var carry: Double; var sdCarry: Double; var bias: Double; var sdOff: Double; var roll: Double }

    private static let bag: [Profile] = [
        Profile(club: "Driver", carry: 238, sdCarry: 9, bias: 4, sdOff: 14, roll: 22),
        Profile(club: "5 Wood", carry: 205, sdCarry: 8, bias: 2, sdOff: 11, roll: 12),
        Profile(club: "4 Hybrid", carry: 190, sdCarry: 7, bias: -2, sdOff: 9, roll: 9),
        Profile(club: "7 Iron", carry: 158, sdCarry: 6, bias: 3, sdOff: 7, roll: 6),
        Profile(club: "PW", carry: 122, sdCarry: 4.5, bias: -1, sdOff: 5, roll: 3),
    ]

    private static func gauss(_ g: inout SystemRandomNumberGenerator) -> Double {
        let u1 = Double.random(in: 0.0001...1, using: &g), u2 = Double.random(in: 0...1, using: &g)
        return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
    }

    @MainActor static func load(into ctx: ModelContext, sessions: Int = 4) {
        var g = SystemRandomNumberGenerator()
        for s in 0..<sessions {
            let improve = 1 - 0.07 * Double(s)          // spread shrinks a little each week
            let session = SimSession(date: Calendar.current.date(byAdding: .day, value: -7 * (sessions - 1 - s), to: .now)!,
                                     source: "Demo", fileName: "demo-session-\(s + 1).csv")
            ctx.insert(session)
            for p in bag {
                for _ in 0..<Int.random(in: 10...14, using: &g) {
                    var carry = p.carry + gauss(&g) * p.sdCarry
                    let off = p.bias * improve + gauss(&g) * p.sdOff * improve + (carry - p.carry) * 0.15
                    if Double.random(in: 0...1, using: &g) < 0.05 { carry *= 0.6 }   // the odd mishit
                    let shot = SimShot(ParsedShot(club: p.club, carry: carry.rounded(toPlaces: 1), offline: off.rounded(toPlaces: 1),
                                                  total: (carry + p.roll + gauss(&g) * 3).rounded(toPlaces: 1)))
                    ctx.insert(shot)
                    shot.session = session
                }
            }
        }
        try? ctx.save()
    }
}

extension Double {
    func rounded(toPlaces p: Int) -> Double {
        let m = pow(10, Double(p))
        return (self * m).rounded() / m
    }
}
