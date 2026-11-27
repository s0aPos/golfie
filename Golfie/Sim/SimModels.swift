import Foundation
import SwiftData

/// One imported simulator / launch-monitor session.
@Model
final class SimSession {
    var date: Date
    var source: String
    var fileName: String
    var importedAt: Date
    @Relationship(deleteRule: .cascade, inverse: \SimShot.session)
    var shots: [SimShot] = []

    init(date: Date, source: String, fileName: String) {
        self.date = date
        self.source = source
        self.fileName = fileName
        self.importedAt = .now
    }

    var clubs: [String] { Array(Set(shots.map(\.club))).sorted { SimCSV.sortKey($0) < SimCSV.sortKey($1) } }
}

/// A single sim shot. Distances in yards; offline + = right of target.
@Model
final class SimShot {
    var session: SimSession?
    var club: String
    var carry: Double
    var offline: Double
    var total: Double?
    var ballSpeed: Double?
    var clubSpeed: Double?
    var launch: Double?
    var spin: Double?
    var peak: Double?

    init(_ p: ParsedShot) {
        club = p.club
        carry = p.carry
        offline = p.offline
        total = p.total
        ballSpeed = p.ballSpeed
        clubSpeed = p.clubSpeed
        launch = p.launch
        spin = p.spin
        peak = p.peak
    }

    var point: DispersionPoint { DispersionPoint(offline: offline, carry: carry, total: total) }
}
