import XCTest
import SwiftUI
@testable import Golfie

final class AccentTests: XCTestCase {
    func testHexRoundTrip() {
        for p in AccentStore.presets {
            XCTAssertEqual(Color(hex: p.hex)?.hexString, p.hex, p.name)
        }
        XCTAssertEqual(Color(hex: "#3ee0c4")?.hexString, "3EE0C4")
    }

    func testRejectsBadHex() {
        XCTAssertNil(Color(hex: "XYZ123"))
        XCTAssertNil(Color(hex: "12345"))
    }

    func testSetPersistsAndIgnoresInvalid() {
        let store = AccentStore.shared
        let original = store.hex
        defer { store.set(hex: original) }

        store.set(hex: "5AB0FF")
        XCTAssertEqual(store.hex, "5AB0FF")
        XCTAssertEqual(UserDefaults.standard.string(forKey: AccentStore.key), "5AB0FF")

        store.set(hex: "nope")
        XCTAssertEqual(store.hex, "5AB0FF", "invalid input must not change the accent")
    }

    func testResultColoursIgnoreAccent() {
        let store = AccentStore.shared
        let original = store.hex
        defer { store.set(hex: original) }
        store.set(hex: "FF9F43")
        XCTAssertEqual(Neu.sgColor(1).hexString, Neu.positive.hexString)
        XCTAssertEqual(Neu.sgColor(-1).hexString, Neu.negative.hexString)
    }
}
