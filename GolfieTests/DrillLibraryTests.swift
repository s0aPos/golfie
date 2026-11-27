import XCTest
@testable import Golfie

final class DrillLibraryTests: XCTestCase {
    func testExactlyFortyUniqueDrills() {
        let all = GolfDrillCatalog.all
        XCTAssertEqual(all.count, 40)
        XCTAssertEqual(Set(all.map(\.id)).count, 40, "ids must be unique")
        XCTAssertEqual(Set(all.map(\.name)).count, 40, "names must be unique")
    }

    func testEveryCategoryHasDrills() {
        for g in DrillGroup.allCases {
            XCTAssertGreaterThanOrEqual(GolfDrillCatalog.all.filter { $0.group == g }.count, 4, g.rawValue)
        }
    }

    func testEveryDrillIsComplete() {
        for d in GolfDrillCatalog.all {
            XCTAssertFalse(d.summary.isEmpty, d.id)
            XCTAssertFalse(d.why.isEmpty, d.id)
            XCTAssertGreaterThanOrEqual(d.steps.count, 3, d.id)
            XCTAssertFalse(d.goal.isEmpty, d.id)
            XCTAssertFalse(d.focus.isEmpty, d.id)
            XCTAssertFalse(d.equipment.isEmpty, d.id)
            XCTAssertTrue((1...3).contains(d.level), d.id)
            XCTAssertGreaterThanOrEqual(d.diagram.elements.count, 2, d.id)
        }
    }

    func testDiagramCoordinatesStayOnCanvas() {
        func ok(_ v: Double) -> Bool { (0...1).contains(v) }
        for d in GolfDrillCatalog.all {
            for e in d.diagram.elements {
                let coords: [Double]
                switch e {
                case .ball(let x, let y), .tee(let x, let y), .coin(let x, let y), .hole(let x, let y), .flag(let x, let y),
                     .headcover(let x, let y), .golfer(let x, let y), .chair(let x, let y), .label(_, let x, let y):
                    coords = [x, y]
                case .stick(let a, let b, let c, let e2), .line(let a, let b, let c, let e2): coords = [a, b, c, e2]
                case .towel(let x, let y, _, _), .zone(let x, let y, _), .ring(let x, let y, _): coords = [x, y]
                case .path(let pts):
                    XCTAssertEqual(pts.count % 2, 0, "\(d.id): path needs x,y pairs")
                    XCTAssertGreaterThanOrEqual(pts.count, 4, "\(d.id): path needs 2+ points")
                    coords = pts
                }
                XCTAssertTrue(coords.allSatisfy(ok), "\(d.id): element off canvas \(e)")
            }
        }
    }

    func testSavedToggleRoundTrip() {
        var raw = ""
        raw = SavedDrills.toggle("clock-drill", in: raw)
        raw = SavedDrills.toggle("tee-gate-driver", in: raw)
        XCTAssertEqual(SavedDrills.ids(raw), ["clock-drill", "tee-gate-driver"])
        raw = SavedDrills.toggle("clock-drill", in: raw)
        XCTAssertEqual(SavedDrills.ids(raw), ["tee-gate-driver"])
    }
}
