import XCTest
@testable import Golfie

final class DrillSuggestionTests: XCTestCase {
    private func sg(_ s: ShotData, _ v: Double) -> ShotSG {
        ShotSG(shot: s, category: StrokesGained.category(s), value: v)
    }
    private func tee(miss: Miss, penalty: Int = 0) -> ShotData {
        ShotData(hole: 1, order: 1, par: 4, club: "Driver", startLie: .tee, startDist: 400,
                 endLie: miss == .none ? .fairway : .rough, endDist: 150, penalty: penalty, miss: miss)
    }
    private func putt(_ ft: Double) -> ShotData {
        ShotData(hole: 1, order: 3, par: 4, club: "Putter", startLie: .green, startDist: ft, endLie: .green, endDist: 2)
    }

    func testEverySuggestedDrillExists() {
        var ids: [String] = []
        for i in 0..<Insights.approachBuckets.count { ids += DrillSuggestions.forApproachBucket(i).drillIDs }
        for c in SGCategory.allCases { ids += DrillSuggestions.forCategory(c, shots: []).drillIDs }
        ids += DrillSuggestions.forCategory(.offTheTee, shots: (0..<5).map { _ in sg(tee(miss: .right), -0.3) }).drillIDs
        ids += DrillSuggestions.forCategory(.offTheTee, shots: (0..<5).map { _ in sg(tee(miss: .left), -0.3) }).drillIDs
        ids += DrillSuggestions.forCategory(.putting, shots: [sg(putt(40), -0.5)]).drillIDs
        ids += DrillSuggestions.forCategory(.putting, shots: [sg(putt(12), -0.5)]).drillIDs
        for id in ids { XCTAssertNotNil(GolfDrillCatalog.drill(id: id), "missing drill \(id)") }
    }

    func testSliceMissesGetPathDrills() {
        let shots = (0..<6).map { _ in sg(tee(miss: .right), -0.3) } + [sg(tee(miss: .left), -0.3)]
        XCTAssertEqual(DrillSuggestions.forCategory(.offTheTee, shots: shots).drillIDs.first, "headcover-outside")
    }

    func testPenaltiesGetFairwayFinder() {
        let shots = [sg(tee(miss: .right, penalty: 1), -1.2)] + (0..<4).map { _ in sg(tee(miss: .none), 0.1) }
        XCTAssertEqual(DrillSuggestions.forCategory(.offTheTee, shots: shots).drillIDs.first, "fairway-finder")
    }

    func testPuttingSplitsByDistance() {
        let lag = [sg(putt(45), -0.6), sg(putt(35), -0.4), sg(putt(4), -0.1)]
        XCTAssertEqual(DrillSuggestions.forCategory(.putting, shots: lag).drillIDs.first, "lag-ladder")
        let short = [sg(putt(4), -0.6), sg(putt(5), -0.5), sg(putt(40), 0.1)]
        XCTAssertEqual(DrillSuggestions.forCategory(.putting, shots: short).drillIDs.first, "clock-drill")
        let mid = [sg(putt(12), -0.7), sg(putt(15), -0.4), sg(putt(4), 0.05)]
        XCTAssertEqual(DrillSuggestions.forCategory(.putting, shots: mid).drillIDs.first, "spot-putt")
    }

    func testBunkerLossesGetBunkerDrills() {
        let sand = ShotData(hole: 1, order: 3, par: 4, club: "SW", startLie: .sand, startDist: 15, endLie: .sand, endDist: 14)
        let chip = ShotData(hole: 2, order: 3, par: 4, club: "LW", startLie: .rough, startDist: 15, endLie: .green, endDist: 5)
        let shots = [sg(sand, -0.9), sg(sand, -0.6), sg(chip, -0.1)]
        XCTAssertEqual(DrillSuggestions.forCategory(.aroundGreen, shots: shots).drillIDs.first, "sand-line")
    }

    func testInsightsNeverRepeatADrill() {
        // Approach is the biggest leak and also has a worst bucket: the second card must not repeat drills.
        let approach = (0..<6).map { i in
            ShotData(hole: i + 1, order: 2, par: 4, club: "PW", startLie: .fairway, startDist: 80, endLie: .green, endDist: 40)
        }
        let round = RoundSG(shots: approach.map { sg($0, -0.5) })
        let all = Insights.all([round]).flatMap(\.drillIDs)
        XCTAssertFalse(all.isEmpty)
        XCTAssertEqual(all.count, Set(all).count)
    }
}
