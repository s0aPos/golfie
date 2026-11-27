import XCTest
@testable import Golfie

/// Stands in for the network so these tests never call the real API (or use up daily requests).
final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data))?
    static var lastRequest: URLRequest?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        let (code, data) = Self.handler?(request) ?? (500, Data())
        let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class CourseAPITests: XCTestCase {
    private func client(key: String = "test-key") -> GolfCourseAPIClient {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubURLProtocol.self]
        return GolfCourseAPIClient(session: URLSession(configuration: cfg), key: key)
    }

    // Shapes taken from the GolfCourseAPI OpenAPI spec (v1.4.0).
    let searchJSON = """
    {"courses":[{"id":"7k2m9qb4","club_name":"Lubbock Country Club","course_name":"Lubbock Country Club",
    "location":{"address":"124 Golf Course Lane, Murray, KY 42071, USA","city":"Murray","state":"KY","country":"United States",
    "latitude":36.6103,"longitude":-88.3148},"tees":{"male":4,"female":3}}]}
    """
    let courseJSON = """
    {"id":"7k2m9qb4","club_name":"Lubbock Country Club","course_name":"Lubbock Country Club",
     "location":{"city":"Murray","state":"KY","country":"United States","latitude":36.6103,"longitude":-88.3148},
     "tees":{"male":[{"tee_name":"Blue","course_rating":75.7,"slope_rating":132,"total_yards":6348,"total_meters":5805,
       "number_of_holes":3,"par_total":12,"holes":[{"par":4,"yardage":484,"handicap":9},{"par":3,"yardage":171,"handicap":17},{"par":5,"yardage":540,"meters":494,"handicap":1}]}],
      "female":[{"tee_name":"Red","total_yards":5100,"par_total":12,"holes":[{"par":4,"yardage":380},{"par":3,"yardage":120},{"par":5,"yardage":430}]}]}}
    """

    func testSearchSendsBearerKeyAndQuery() async throws {
        StubURLProtocol.handler = { _ in (200, Data(self.searchJSON.utf8)) }
        let results = try await client().search("lubbock")
        let req = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        XCTAssertEqual(req.url?.path, "/v1/search")
        XCTAssertEqual(URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "lubbock")

        XCTAssertEqual(results.count, 1)
        let c = results[0]
        XCTAssertEqual(c.id, "7k2m9qb4")
        XCTAssertEqual(c.displayName, "Lubbock Country Club")
        XCTAssertEqual(c.location?.summary, "Murray, KY, United States")
        XCTAssertEqual(c.teeCount, 7, "search results carry only tee counts")
        XCTAssertTrue(c.allTees.isEmpty, "full tees need the details request")
    }

    func testCourseDetailsDecodeTeesAndHoles() async throws {
        StubURLProtocol.handler = { _ in (200, Data(self.courseJSON.utf8)) }
        let c = try await client().course(id: "7k2m9qb4")
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.path, "/v1/courses/7k2m9qb4")
        XCTAssertEqual(c.tees?.male?.first?.tee_name, "Blue")
        XCTAssertEqual(c.tees?.male?.first?.holes?.map(\.par), [4, 3, 5])
        XCTAssertEqual(c.tees?.male?.first?.holes?.map(\.yardage), [484, 171, 540])
        XCTAssertEqual(c.tees?.male?.first?.holes?.map(\.handicap), [9, 17, 1])
        XCTAssertEqual(c.tees?.female?.first?.holes?.first?.handicap, nil, "missing fields are fine")
        XCTAssertEqual(c.allTees.count, 2)
    }

    func testErrorsAreFriendly() async {
        for (code, needle) in [(401, "didn't accept your key"), (429, "35 a day"), (500, "(500)")] {
            StubURLProtocol.handler = { _ in (code, Data()) }
            do { _ = try await client().search("x"); XCTFail("expected \(code) to throw") }
            catch { XCTAssertTrue(error.localizedDescription.contains(needle), "\(code): \(error.localizedDescription)") }
        }
    }

    func testMissingKeyNeverCallsTheNetwork() async {
        StubURLProtocol.lastRequest = nil
        do { _ = try await client(key: "$(GOLF_COURSE_API_KEY)").search("x"); XCTFail() }
        catch { XCTAssertEqual(error as? GolfCourseAPIClient.APIError, .missingKey) }
        XCTAssertNil(StubURLProtocol.lastRequest)
    }

    func testUnexpectedJSONIsReportedNotCrashed() async {
        StubURLProtocol.handler = { _ in (200, Data("<html>oops</html>".utf8)) }
        do { _ = try await client().search("x"); XCTFail() }
        catch { XCTAssertEqual(error as? GolfCourseAPIClient.APIError, .decoding) }
    }
}
