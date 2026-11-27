import XCTest
import SwiftData
@testable import Golfie

@MainActor
final class CourseImportTests: XCTestCase {
    // Shaped like the GolfCourseAPI course-details response (OpenAPI v1.4.0).
    let raw = Data("""
    {"id":"7k2m9qb4","club_name":"Lubbock Country Club","course_name":"North",
     "location":{"address":"124 Golf Course Lane","city":"Murray","state":"KY","country":"United States","latitude":36.6103,"longitude":-88.3148},
     "scorecard_url":"https://example.com/card",
     "tees":{"male":[{"tee_name":"Blue","course_rating":72.1,"slope_rating":131,"bogey_rating":97.4,"total_yards":1195,"total_meters":1093,
                     "number_of_holes":3,"par_total":12,"front_course_rating":36.0,"front_slope_rating":130,
                     "holes":[{"par":4,"yardage":484,"meters":443,"handicap":9},{"par":3,"yardage":171,"handicap":17},{"par":5,"yardage":540,"handicap":1}]},
                    {"tee_name":"White","course_rating":70.0,"slope_rating":125,"total_yards":1080,"par_total":12,
                     "holes":[{"par":4,"yardage":440,"handicap":9},{"par":3,"yardage":150,"handicap":17},{"par":5,"yardage":490,"handicap":1}]},
                    {"tee_name":"Broken","holes":[]}],
             "female":[{"tee_name":"Red","course_rating":71.5,"slope_rating":122,"total_yards":950,"par_total":12,
                        "holes":[{"par":4,"yardage":380,"handicap":7},{"par":3,"yardage":120,"handicap":15},{"par":5,"yardage":450,"handicap":3}]}]}}
    """.utf8)

    private var container: ModelContainer!
    private var ctx: ModelContext { container.mainContext }

    override func setUp() async throws {
        let schema = Schema(GolfieSchema.models)
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    private func apiCourse() throws -> APICourse { try GolfCourseAPIClient.decodeCourse(raw) }

    func testAllTeesAreKeptWithEveryField() throws {
        let tees = CourseImporter.savedTees(try apiCourse())
        XCTAssertEqual(tees.map(\.name), ["Blue", "White", "Red"], "tees without holes are skipped")
        XCTAssertEqual(tees.map(\.gender), ["male", "male", "female"])
        let blue = tees[0]
        XCTAssertEqual(blue.courseRating, 72.1)
        XCTAssertEqual(blue.slopeRating, 131)
        XCTAssertEqual(blue.bogeyRating, 97.4)
        XCTAssertEqual(blue.totalMeters, 1093)
        XCTAssertEqual(blue.frontCourseRating, 36.0)
        XCTAssertEqual(blue.frontSlopeRating, 130)
        XCTAssertEqual(blue.holes.map(\.handicap), [9, 17, 1])
        XCTAssertEqual(blue.holes.first?.meters, 443)
        XCTAssertEqual(blue.summary, "Par 12 · 1,195 yd · 72.1 / 131")
    }

    func testImportStoresEverythingLocally() throws {
        let c = try apiCourse()
        let white = CourseImporter.savedTees(c)[1]
        let course = try XCTUnwrap(CourseImporter.makeCourse(from: c, chosen: white, raw: raw))
        ctx.insert(course)
        try ctx.save()

        let saved = try XCTUnwrap(ctx.fetch(FetchDescriptor<Course>()).first)
        XCTAssertEqual(saved.apiCourseID, "7k2m9qb4")
        XCTAssertEqual(saved.name, "Lubbock Country Club – North")
        XCTAssertEqual(saved.clubName, "Lubbock Country Club")
        XCTAssertEqual(saved.locationText, "Murray, KY, United States")
        XCTAssertEqual(saved.address, "124 Golf Course Lane")
        XCTAssertEqual(saved.latitude, 36.6103)
        XCTAssertEqual(saved.tees.count, 3)
        // The chosen tee is the scorecard.
        XCTAssertEqual(saved.teeName, "White")
        XCTAssertEqual(saved.yards, [440, 150, 490])
        XCTAssertEqual(saved.strokeIndexes, [9, 17, 1])
        XCTAssertEqual(saved.activeTee?.slopeRating, 125)
        // The untouched API response is kept, including fields Golfie doesn't model (scorecard_url).
        let json = try XCTUnwrap(saved.apiRawJSON.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        XCTAssertEqual(json["scorecard_url"] as? String, "https://example.com/card")
    }

    func testSwitchingTeesNeedsNoNetwork() throws {
        let c = try apiCourse()
        let course = try XCTUnwrap(CourseImporter.makeCourse(from: c, chosen: CourseImporter.savedTees(c)[0], raw: raw))
        let red = try XCTUnwrap(course.tees.first { $0.name == "Red" })
        course.useTee(red)
        XCTAssertEqual(course.teeName, "Red")
        XCTAssertEqual(course.teeGender, "female")
        XCTAssertEqual(course.yards, [380, 120, 450])
        XCTAssertEqual(course.strokeIndexes, [7, 15, 3])
        XCTAssertEqual(course.activeTee?.courseRating, 71.5)
    }

    func testBackupKeepsTeesAndRawData() throws {
        let c = try apiCourse()
        let course = try XCTUnwrap(CourseImporter.makeCourse(from: c, chosen: CourseImporter.savedTees(c)[0], raw: raw))
        ctx.insert(course)
        let r = Round(courseName: course.name, pars: course.pars, yards: course.yards)
        r.teeName = "Blue"
        ctx.insert(r)
        try ctx.save()

        let defaults = UserDefaults(suiteName: "golfie.import.tests.\(UUID().uuidString)")!
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("s-\(UUID().uuidString).json")
        let accent = AccentStore.shared.hex
        defer { AccentStore.shared.set(hex: accent); try? FileManager.default.removeItem(at: file) }

        let data = try BackupService.encode(BackupService.make(ctx, defaults: defaults, strokesFile: file))
        try BackupService.restore(BackupService.decode(data), into: ctx, defaults: defaults, strokesFile: file)

        let back = try XCTUnwrap(ctx.fetch(FetchDescriptor<Course>()).first)
        XCTAssertEqual(back.tees.map(\.name), ["Blue", "White", "Red"])
        XCTAssertEqual(back.city, "Murray")
        XCTAssertEqual(back.apiRawJSON, raw)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Round>()).first?.teeName, "Blue")
    }

    func testOldBackupWithoutTeesStillLoads() throws {
        let old = """
        {"version":1,"exportedAt":"2026-11-27T12:00:00Z",
         "courses":[{"name":"Old GC","createdAt":"2026-11-01T12:00:00Z","pars":[4],"yards":[400],"strokeIndexes":[1]}],
         "rounds":[{"date":"2026-11-02T12:00:00Z","courseName":"Old GC","pars":[4],"yards":[400],"finished":true,"notes":"","shots":[]}],
         "clubs":[],"simSessions":[],"puttingStrokes":[],"puttingDrillCompletions":{},"prefs":{}}
        """
        let b = try BackupService.decode(Data(old.utf8))
        XCTAssertNil(b.courses.first?.tees)
        XCTAssertNil(b.rounds.first?.teeName)
    }
}
