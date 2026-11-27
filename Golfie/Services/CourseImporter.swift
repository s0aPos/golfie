import Foundation

/// Turns a GolfCourseAPI course into a local `Course`, keeping every tee and every field.
enum CourseImporter {
    /// All tees with usable hole data, men's first then women's.
    static func savedTees(_ c: APICourse) -> [SavedTee] {
        let groups: [(String, [APITee])] = [("male", c.tees?.male ?? []), ("female", c.tees?.female ?? [])]
        return groups.flatMap { gender, tees in
            tees.compactMap { t -> SavedTee? in
                let holes = (t.holes ?? []).map {
                    SavedTee.SavedHole(par: $0.par ?? 4, yardage: $0.yardage ?? 0, meters: $0.meters, handicap: $0.handicap ?? 0)
                }
                guard !holes.isEmpty else { return nil }
                return SavedTee(name: (t.tee_name?.isEmpty == false ? t.tee_name! : "Tee"), gender: gender,
                                courseRating: t.course_rating, slopeRating: t.slope_rating, bogeyRating: t.bogey_rating,
                                totalYards: t.total_yards, totalMeters: t.total_meters, numberOfHoles: t.number_of_holes,
                                parTotal: t.par_total,
                                frontCourseRating: t.front_course_rating, frontSlopeRating: t.front_slope_rating,
                                frontBogeyRating: t.front_bogey_rating,
                                backCourseRating: t.back_course_rating, backSlopeRating: t.back_slope_rating,
                                backBogeyRating: t.back_bogey_rating,
                                holes: holes)
            }
        }
    }

    /// Builds the course with `chosen` as its scorecard. Returns nil if no tee has hole data.
    static func makeCourse(from c: APICourse, chosen: SavedTee, raw: Data?) -> Course? {
        let tees = savedTees(c)
        guard !tees.isEmpty else { return nil }
        let course = Course(name: c.displayName, pars: [], yards: [], apiCourseID: c.id)
        course.clubName = c.club_name
        course.courseName = c.course_name
        course.address = c.location?.address
        course.city = c.location?.city
        course.state = c.location?.state
        course.country = c.location?.country
        course.latitude = c.location?.latitude
        course.longitude = c.location?.longitude
        course.apiRawJSON = raw
        course.tees = tees
        course.useTee(tees.first { $0 == chosen } ?? tees[0])
        return course
    }
}
