import Foundation

/// Client for golfcourseapi.com.
///
/// Endpoints and auth follow the provider's public docs as best understood:
/// `GET /v1/search?search_query=` and `GET /v1/courses/{id}` with header
/// `Authorization: Key <API_KEY>`. All response fields are optional so missing
/// data never breaks decoding.
struct GolfCourseAPIClient {
    static let baseURL = URL(string: "https://api.golfcourseapi.com/v1")!

    /// Read from Info.plist, which pulls it from Config/Secrets.xcconfig.
    static var apiKey: String {
        (Bundle.main.object(forInfoDictionaryKey: "GOLF_COURSE_API_KEY") as? String)?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }
    static var isConfigured: Bool { !apiKey.isEmpty && !apiKey.hasPrefix("$(") }

    enum APIError: LocalizedError {
        case missingKey, http(Int), decoding
        var errorDescription: String? {
            switch self {
            case .missingKey: "No API key. Add GOLF_COURSE_API_KEY to Config/Secrets.xcconfig and rebuild."
            case .http(401): "The API rejected the key (401). Check Config/Secrets.xcconfig."
            case .http(429): "Daily request limit reached. Try again tomorrow."
            case .http(let code): "Server error (\(code))."
            case .decoding: "Unexpected response format from the course API."
            }
        }
    }

    func search(_ query: String) async throws -> [APICourse] {
        var comps = URLComponents(url: Self.baseURL.appendingPathComponent("search"), resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "search_query", value: query)]
        let resp: SearchResponse = try await get(comps.url!)
        return resp.courses ?? []
    }

    func course(id: Int) async throws -> APICourse {
        let url = Self.baseURL.appendingPathComponent("courses/\(id)")
        let data = try await raw(url)
        // Some responses wrap the course in {"course": {...}}; accept either.
        if let wrapped = try? JSONDecoder().decode(CourseResponse.self, from: data), let c = wrapped.course { return c }
        guard let c = try? JSONDecoder().decode(APICourse.self, from: data) else { throw APIError.decoding }
        return c
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        let data = try await raw(url)
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw APIError.decoding }
    }

    private func raw(_ url: URL) async throws -> Data {
        guard Self.isConfigured else { throw APIError.missingKey }
        var req = URLRequest(url: url)
        req.setValue("Key \(Self.apiKey)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw APIError.http(code) }
        return data
    }
}

// MARK: - DTOs

struct SearchResponse: Decodable { var courses: [APICourse]? }
struct CourseResponse: Decodable { var course: APICourse? }

struct APICourse: Decodable, Identifiable, Hashable {
    var id: Int
    var club_name: String?
    var course_name: String?
    var location: APILocation?
    var tees: APITees?

    var displayName: String {
        let club = club_name ?? "", course = course_name ?? ""
        if club.isEmpty { return course.isEmpty ? "Course \(id)" : course }
        if course.isEmpty || course == club { return club }
        return "\(club) – \(course)"
    }
    var allTees: [APITee] { (tees?.male ?? []) + (tees?.female ?? []) }
}

struct APILocation: Decodable, Hashable {
    var address: String?
    var city: String?
    var state: String?
    var country: String?
    var latitude: Double?
    var longitude: Double?
    var summary: String { [city, state, country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }
}

struct APITees: Decodable, Hashable {
    var male: [APITee]?
    var female: [APITee]?
}

struct APITee: Decodable, Hashable {
    var tee_name: String?
    var course_rating: Double?
    var slope_rating: Int?
    var total_yards: Int?
    var par_total: Int?
    var holes: [APIHole]?
}

struct APIHole: Decodable, Hashable {
    var par: Int?
    var yardage: Int?
    var handicap: Int?
}
