import XCTest
@testable import Golfie

/// Sample files modelled on typical Foresight / Uneekor / SkyTrak exports (layouts vary by software version).
final class SimTests: XCTestCase {

    let foresight = """
    Foresight Sports FSX Pro Session Export
    Player,Club,Ball Speed,Launch Angle,Back Spin,Side Spin,Carry,Total,Offline,Peak Height
    ,,(mph),(deg),(rpm),(rpm),(yds),(yds),(yds),(yds)
    Jack,7 Iron,118.2,17.1,6810,-210,158.3,165.0,-4.2,29.1
    Jack,7 Iron,116.9,16.4,6990,150,155.1,161.8,3.6,27.8
    Jack,Driver,158.0,12.9,2550,300,241.7,262.1,12.4,33.0
    Average,,,,,,151.5,163.4,0.0,28.4
    """

    let uneekor = """
    Club,Ball Speed (mph),Launch Angle (°),Back Spin (rpm),Carry (yds),Total (yds),Offline (yds),Club Speed (mph)
    7i,117.5,16.9,6900,157.0,164.0,4.1 L,88.0
    7i,119.0,17.4,6700,160.2,167.1,2.0 R,89.1
    PW,98.2,24.0,8900,121.4,124.9,1.1 L,74.3
    """

    let skytrak = """
    Shot,Club,Ball Speed,Launch Angle,Back Spin,Side Angle,Carry,Roll,Total,Side Carry
    1,DR,156.4,13.1,2600,1.2,238.5,20.1,258.6,R 8.0
    2,DR,152.0,11.8,2400,-2.0,231.2,22.0,253.2,L 14.5
    3,4H,131.0,14.0,4200,0.5,189.9,9.2,199.1,1.3
    """

    let metric = """
    Club;Carry (m);Total (m);Offline (m)
    7 Iron;145,0;151,2;-3,5
    7 Iron;143,5;149,0;2,0
    """

    func testForesightLayout() throws {
        let t = try XCTUnwrap(SimCSV.read(foresight, fileName: "fsx.csv"))
        XCTAssertEqual(t.source, "Foresight")
        XCTAssertEqual(t.units.count, 10, "units row detected and skipped")
        let m = SimCSV.detectMapping(headers: t.headers)
        XCTAssertEqual(m[.club], 1); XCTAssertEqual(m[.carry], 6); XCTAssertEqual(m[.total], 7)
        XCTAssertEqual(m[.offline], 8); XCTAssertEqual(m[.spin], 4); XCTAssertEqual(m[.peak], 9)
        let r = SimCSV.extract(t, mapping: m, meters: false, flipLR: false)
        XCTAssertEqual(r.shots.count, 3)
        XCTAssertEqual(r.skipped, 1, "Average row skipped")
        XCTAssertEqual(r.shots[0].offline, -4.2, accuracy: 1e-9)
        XCTAssertEqual(r.shots[2].club, "Driver")
    }

    func testUneekorLateralLetters() throws {
        let t = try XCTUnwrap(SimCSV.read(uneekor, fileName: "uneekor_view.csv"))
        XCTAssertEqual(t.source, "Uneekor")
        let m = SimCSV.detectMapping(headers: t.headers)
        XCTAssertEqual(m[.clubSpeed], 7); XCTAssertEqual(m[.ballSpeed], 1)
        let r = SimCSV.extract(t, mapping: m, meters: false, flipLR: false)
        XCTAssertEqual(r.shots.map(\.club), ["7 Iron", "7 Iron", "PW"])
        XCTAssertEqual(r.shots[0].offline, -4.1, accuracy: 1e-9)
        XCTAssertEqual(r.shots[1].offline, 2.0, accuracy: 1e-9)
    }

    func testSkyTrakLayout() throws {
        let t = try XCTUnwrap(SimCSV.read(skytrak, fileName: "SkyTrak_Range.csv"))
        XCTAssertEqual(t.source, "SkyTrak")
        let m = SimCSV.detectMapping(headers: t.headers)
        XCTAssertEqual(m[.offline], 9, "Side Carry, not Side Angle")
        XCTAssertEqual(m[.total], 8)
        let r = SimCSV.extract(t, mapping: m, meters: false, flipLR: false)
        XCTAssertEqual(r.shots.map(\.club), ["Driver", "Driver", "4 Hybrid"])
        XCTAssertEqual(r.shots[0].offline, 8.0, accuracy: 1e-9)
        XCTAssertEqual(r.shots[1].offline, -14.5, accuracy: 1e-9)
    }

    func testMetricSemicolonDecimalComma() throws {
        let t = try XCTUnwrap(SimCSV.read(metric))
        let m = SimCSV.detectMapping(headers: t.headers)
        XCTAssertTrue(SimCSV.detectMeters(t, m))
        let r = SimCSV.extract(t, mapping: m, meters: true, flipLR: false)
        XCTAssertEqual(r.shots.count, 2)
        XCTAssertEqual(r.shots[0].carry, 145.0 * SimCSV.metersToYards, accuracy: 1e-6)
        XCTAssertEqual(r.shots[0].offline, -3.5 * SimCSV.metersToYards, accuracy: 1e-6)
    }

    func testFlipLeftRight() throws {
        let t = try XCTUnwrap(SimCSV.read(uneekor))
        let m = SimCSV.detectMapping(headers: t.headers)
        let r = SimCSV.extract(t, mapping: m, meters: false, flipLR: true)
        XCTAssertEqual(r.shots[0].offline, 4.1, accuracy: 1e-9)
    }

    func testRejectsFileWithoutHeaders() {
        XCTAssertNil(SimCSV.read("name,score\nbob,3\n"))
    }

    func testClubNames() {
        let cases: [(String, String)] = [
            ("7i", "7 Iron"), ("I7", "7 Iron"), ("7-Iron", "7 Iron"), ("DR", "Driver"), ("1W", "Driver"),
            ("3W", "3 Wood"), ("5 Wood", "5 Wood"), ("4H", "4 Hybrid"), ("Hybrid 3", "3 Hybrid"),
            ("Pitching Wedge", "PW"), ("AW", "GW"), ("SW", "SW"), ("56°", "56° Wedge"), ("52W", "52° Wedge"),
        ]
        for (raw, want) in cases { XCTAssertEqual(SimCSV.normalizeClub(raw), want, raw) }
        let sorted = ["PW", "Driver", "7 Iron", "52° Wedge", "4 Hybrid", "3 Wood", "SW"].sorted { SimCSV.sortKey($0) < SimCSV.sortKey($1) }
        XCTAssertEqual(sorted, ["Driver", "3 Wood", "4 Hybrid", "7 Iron", "PW", "52° Wedge", "SW"])
    }

    func testNumberParsing() {
        XCTAssertEqual(SimCSV.number("152.4 yds"), 152.4)
        XCTAssertEqual(SimCSV.number("1,234"), 1234)
        XCTAssertEqual(SimCSV.number("12,5"), 12.5)
        XCTAssertNil(SimCSV.number("-"))
        XCTAssertEqual(SimCSV.lateral("3.2L"), -3.2)
        XCTAssertEqual(SimCSV.lateral("Right 4"), 4)
    }

    // MARK: Dispersion maths

    func testStatsAndEllipse() throws {
        // Symmetric pattern: mean (0, 150), offline σ = carry σ for an axis-aligned square → circle.
        let pts = [(-5.0, 145.0), (5.0, 145.0), (-5.0, 155.0), (5.0, 155.0)].map { DispersionPoint(offline: $0.0, carry: $0.1) }
        let st = try XCTUnwrap(Dispersion.stats(pts))
        XCTAssertEqual(st.meanCarry, 150, accuracy: 1e-9)
        XCTAssertEqual(st.meanOffline, 0, accuracy: 1e-9)
        XCTAssertEqual(st.sdOffline, st.sdCarry, accuracy: 1e-9)
        XCTAssertEqual(st.covariance, 0, accuracy: 1e-9)
        let r = st.sdOffline * DispersionStats.k95
        for p in st.ellipse(k: DispersionStats.k95) {
            XCTAssertEqual(hypot(p.offline, p.carry - 150), r, accuracy: 1e-6, "every ellipse point sits on the circle")
        }
        XCTAssertEqual(st.biasText, "On line")
    }

    func testTiltedEllipseFollowsCorrelation() throws {
        // Shots further right also go longer: the ellipse's long axis should tilt up-right.
        let pts = (0..<20).map { i -> DispersionPoint in
            let x = Double(i) - 10
            return DispersionPoint(offline: x, carry: 150 + x + (i.isMultiple(of: 2) ? 1 : -1))
        }
        let st = try XCTUnwrap(Dispersion.stats(pts))
        XCTAssertGreaterThan(st.covariance, 0)
        let e = st.ellipse(k: 2)
        let far = try XCTUnwrap(e.max { hypot($0.offline - st.meanOffline, $0.carry - st.meanCarry) < hypot($1.offline - st.meanOffline, $1.carry - st.meanCarry) })
        XCTAssertGreaterThan((far.offline - st.meanOffline) * (far.carry - st.meanCarry), 0, "long axis in the up-right / down-left quadrants")
    }

    func testMishitFilter() {
        let pts = [150, 152, 148, 151, 90].map { DispersionPoint(offline: 0, carry: Double($0)) }
        XCTAssertEqual(Dispersion.withoutMishits(pts).count, 4)
    }
}
