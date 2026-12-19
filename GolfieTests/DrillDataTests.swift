import XCTest
@testable import Golfie

/// Integrity of the bundled drill content (the same files the website serves).
final class DrillDataTests: XCTestCase {
    let store = DrillStore.shared

    func testEverythingLoads() {
        XCTAssertEqual(store.drills.count, 40)
        XCTAssertEqual(store.faults.count, 22)
        XCTAssertGreaterThanOrEqual(store.plans.count, 8)
        XCTAssertGreaterThanOrEqual(store.programs.count, 4)
        XCTAssertEqual(Set(store.drills.map(\.id)).count, 40, "drill ids unique")
        XCTAssertEqual(Set(store.drills.map(\.name)).count, 40, "drill names unique")
    }

    func testEveryDrillIsInDepth() {
        for d in store.drills {
            XCTAssertEqual(d.progressions.map(\.level), [.easier, .standard, .harder], d.id)
            XCTAssertGreaterThanOrEqual(d.mistakes.count, 2, d.id)
            XCTAssertFalse(d.feel.isEmpty, d.id)
            XCTAssertFalse(d.moveOnWhen.isEmpty, d.id)
            XCTAssertGreaterThanOrEqual(d.steps.count, 3, d.id)
            XCTAssertFalse(d.goal(for: .harder).isEmpty, d.id)
            for p in d.progressions { XCTAssertFalse(p.goal.isEmpty, "\(d.id) \(p.level)") }
        }
    }

    func testEveryDrillHasAnExistingCategory() {
        for g in DrillGroup.allCases {
            XCTAssertGreaterThanOrEqual(store.drills.filter { $0.group == g }.count, 4, g.rawValue)
        }
    }

    func testFaultsReferenceRealDrillsAndAgreeWithDrills() {
        for f in store.faults {
            XCTAssertFalse(f.causes.isEmpty, f.id)
            XCTAssertGreaterThanOrEqual(f.signs.count, 2, f.id)
            for id in f.allDrillIDs {
                let d = store.drill(id: id)
                XCTAssertNotNil(d, "\(f.id) → \(id)")
                XCTAssertTrue(d?.faults.contains(f.id) ?? false, "\(id).faults should list \(f.id)")
            }
        }
        for d in store.drills {
            for fid in d.faults { XCTAssertNotNil(store.fault(id: fid), "\(d.id) → \(fid)") }
        }
    }

    func testPlansAndProgramsReferenceRealThings() {
        for p in store.plans {
            XCTAssertFalse(p.blocks.isEmpty, p.id)
            for b in p.blocks { XCTAssertNotNil(store.drill(id: b.drill), "\(p.id) → \(b.drill)") }
            XCTAssertGreaterThan(p.minutes, 0)
        }
        for pr in store.programs {
            XCTAssertGreaterThan(pr.sessionCount, 0)
            for w in pr.weeks { for s in w.sessions { XCTAssertNotNil(store.plan(id: s), "\(pr.id) → \(s)") } }
        }
    }

    func testCameraConfigsAreUsable() {
        for d in store.drills {
            guard let cam = d.camera else { continue }
            switch cam.mode {
            case .pose:
                let checks = cam.checks ?? []
                XCTAssertFalse(checks.isEmpty, d.id)
                XCTAssertNotNil(cam.view, d.id)
                for c in checks {
                    XCTAssertEqual(c.metric.view, cam.view, "\(d.id): \(c.metric) needs \(c.metric.view)")
                    XCTAssertTrue(c.min != nil || c.max != nil, d.id)
                }
            case .putting:
                XCTAssertEqual(d.group, .putting, d.id)
                XCTAssertFalse((cam.putting ?? []).isEmpty, d.id)
            case .review:
                XCTAssertNotNil(cam.view, d.id)
                XCTAssertFalse((cam.note ?? "").isEmpty, d.id)
            }
        }
        XCTAssertGreaterThanOrEqual(store.drills.filter { $0.camera != nil }.count, 20)
    }

    func testDiagramsStayOnCanvas() {
        func ok(_ v: Double) -> Bool { (0...1).contains(v) }
        for d in store.drills {
            XCTAssertGreaterThanOrEqual(d.diagram.elements.count, 2, d.id)
            for e in d.diagram.elements {
                let coords: [Double]
                switch e {
                case .ball(let x, let y), .tee(let x, let y), .coin(let x, let y), .hole(let x, let y), .flag(let x, let y),
                     .headcover(let x, let y), .golfer(let x, let y), .chair(let x, let y), .label(_, let x, let y):
                    coords = [x, y]
                case .stick(let a, let b, let c, let e2), .line(let a, let b, let c, let e2): coords = [a, b, c, e2]
                case .towel(let x, let y, _, _), .zone(let x, let y, _), .ring(let x, let y, _): coords = [x, y]
                case .path(let pts): coords = pts; XCTAssertEqual(pts.count % 2, 0, d.id)
                }
                XCTAssertTrue(coords.allSatisfy(ok), "\(d.id): \(e)")
            }
        }
    }

    func testLevelsChangeGoalAndAttempts() throws {
        let ff = try XCTUnwrap(store.drill(id: "fairway-finder"))
        XCTAssertEqual(ff.scoring(for: .standard), .rate(attempts: 14))
        XCTAssertNotEqual(ff.goal(for: .easier), ff.goal(for: .harder))
        let par18 = try XCTUnwrap(store.drill(id: "par-18"))
        XCTAssertEqual(par18.scoring(for: .harder), .score(unit: "strokes", higherIsBetter: false), "score drills keep their scoring")
    }

    /// The website serves copies of these files; they must match exactly.
    func testWebsiteDataMatchesApp() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for name in ["drills", "faults", "plans", "programs"] {
            let app = try Data(contentsOf: repo.appendingPathComponent("Golfie/Resources/\(name).json"))
            let site = repo.appendingPathComponent("docs/data/\(name).json")
            guard FileManager.default.fileExists(atPath: site.path) else { continue }   // site not built yet
            XCTAssertEqual(app, try Data(contentsOf: site), "\(name).json differs: run Tools/sync_site.sh")
        }
    }
}
