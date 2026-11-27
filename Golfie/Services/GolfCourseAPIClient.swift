import Foundation

/// Client for golfcourseapi.com, written against its OpenAPI spec (v1.4.0):
/// - `GET /v1/search?search_query=` → `{ "courses": [CourseSummary] }` (tees are only counts here)
/// - `GET /v1/courses/{id}` → `Course` (full tee boxes, split into `male` / `female`)
/// - Auth: `Authorization: Bearer <API key>`
/// - Course ids are 8-character strings such as `7k2m9qb4`.
/// The free plan allows 35 requests a day; importing one course costs 2 (search + details).
/// Every response field is optional so missing data never breaks decoding.
struct GolfCourseAPIClient {
    static let baseURL = URL(string: "https://api.golfcourseapi.com/v1")!

    /// Read from Info.plist, which pulls it from Config/Secrets.xcconfig.
    static var apiKey: String {
        (Bundle.main.object(forInfoDictionaryKey: "GOLF_COURSE_API_KEY") as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }
    static var isConfigured: Bool { !apiKey.isEmpty && !apiKey.hasPrefix("$(") }

    var session: URLSession = .shared
    var key: String = GolfCourseAPIClient.apiKey

    enum APIError: LocalizedError, Equatable {
        case missingKey, http(Int), decoding, offline
        var errorDescription: String? {
            switch self {
            case .missingKey: "No API key yet. Add GOLF_COURSE_API_KEY to Config/Secrets.xcconfig and rebuild."
            case .http(401): "The API didn't accept your key (401). Check it was pasted into Config/Secrets.xcconfig exactly, then rebuild."
            case .http(403): "Your GolfCourseAPI plan doesn't allow that request (403)."
            case .http(404): "That course wasn't found (404)."
            case .http(429): "You've used today's free requests (35 a day). Try again tomorrow."
            case .http(let code): "The course API returned an error (\(code)). Try again in a moment."
            case .decoding: "The course API sent data Golfie didn't understand."
            case .offline: "Couldn't reach the course API. Check your internet connection."
            }
        }
    }

    func search(_ query: String) async throws -> [APICourse] {
        var comps = URLComponents(url: Self.baseURL.appendingPathComponent("search"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "search_query", value: query)]
        let data = try await raw(comps.url!)
        do { return try JSONDecoder().decode(SearchResponse.self, from: data).courses ?? [] }
        catch { throw APIError.decoding }
    }

    func course(id: String) async throws -> APICourse {
        try await courseWithRaw(id: id).course
    }

    /// The decoded course plus the exact bytes the API sent, so every field can be kept on the phone.
    func courseWithRaw(id: String) async throws -> (course: APICourse, raw: Data) {
        let url = Self.baseURL.appendingPathComponent("courses").appendingPathComponent(id)
        let data = try await raw(url)
        return (try Self.decodeCourse(data), data)
    }

    /// The spec returns the course object directly; also accept a `{"course": …}` wrapper just in case.
    static func decodeCourse(_ data: Data) throws -> APICourse {
        if let c = try? JSONDecoder().decode(APICourse.self, from: data), !c.id.isEmpty { return c }
        if let w = try? JSONDecoder().decode(CourseResponse.self, from: data), let c = w.course { return c }
        throw APIError.decoding
    }

    private func raw(_ url: URL) async throws -> Data {
        let k = key.trimmingCharacters(in: .whitespaces)
        guard !k.isEmpty, !k.hasPrefix("$(") else { throw APIError.missingKey }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(k)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: req) }
        catch { throw APIError.offline }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw APIError.http(code) }
        return data
    }
}

// MARK: - DTOs

struct SearchResponse: Decodable { var courses: [APICourse]? }
struct CourseResponse: Decodable { var course: APICourse? }

struct APICourse: Decodable, Identifiable, Hashable {
    var id: String
    var club_name: String?
    var course_name: String?
    var location: APILocation?
    var tees: APITees?

    enum CodingKeys: String, CodingKey { case id, club_name, course_name, location, tees }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        // Ids are strings in the current API; accept a number too, defensively.
        if let s = try? c.decode(String.self, forKey: .id) { id = s }
        else if let n = try? c.decode(Int.self, forKey: .id) { id = String(n) }
        else { id = "" }
        club_name = try? c.decodeIfPresent(String.self, forKey: .club_name)
        course_name = try? c.decodeIfPresent(String.self, forKey: .course_name)
        location = try? c.decodeIfPresent(APILocation.self, forKey: .location)
        tees = try? c.decodeIfPresent(APITees.self, forKey: .tees)
    }

    var displayName: String {
        let club = club_name ?? "", course = course_name ?? ""
        if club.isEmpty { return course.isEmpty ? "Course \(id)" : course }
        if course.isEmpty || course == club { return club }
        return "\(club) – \(course)"
    }
    var allTees: [APITee] { (tees?.male ?? []) + (tees?.female ?? []) }
    /// From search results: how many tee boxes exist (full details need a second request).
    var teeCount: Int { (tees?.maleCount ?? 0) + (tees?.femaleCount ?? 0) }
}

struct APILocation: Decodable, Hashable {
    var address: String?
    var city: String?
    var state: String?
    var country: String?
    var latitude: Double?
    var longitude: Double?
    var summary: String {
        let parts = [city, state, country].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? (address ?? "") : parts.joined(separator: ", ")
    }
}

/// Search results give a count per grouping (`{"male": 4}`); course details give arrays of tee boxes.
struct APITees: Decodable, Hashable {
    var male: [APITee]?
    var female: [APITee]?
    var maleCount: Int?
    var femaleCount: Int?

    enum CodingKeys: String, CodingKey { case male, female }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        male = try? c.decodeIfPresent([APITee].self, forKey: .male)
        female = try? c.decodeIfPresent([APITee].self, forKey: .female)
        maleCount = male?.count ?? (try? c.decodeIfPresent(Int.self, forKey: .male))
        femaleCount = female?.count ?? (try? c.decodeIfPresent(Int.self, forKey: .female))
    }
}

struct APITee: Decodable, Hashable {
    var tee_name: String?
    var course_rating: Double?
    var slope_rating: Int?
    var bogey_rating: Double?
    var total_yards: Int?
    var total_meters: Int?
    var number_of_holes: Int?
    var par_total: Int?
    var front_course_rating: Double?
    var front_slope_rating: Int?
    var front_bogey_rating: Double?
    var back_course_rating: Double?
    var back_slope_rating: Int?
    var back_bogey_rating: Double?
    var holes: [APIHole]?
}

struct APIHole: Decodable, Hashable {
    var par: Int?
    var yardage: Int?
    var meters: Int?
    var handicap: Int?
}
