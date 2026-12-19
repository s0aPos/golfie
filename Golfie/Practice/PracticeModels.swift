import Foundation
import SwiftData

/// One completed (or partly completed) practice session run from a plan.
@Model
final class PracticeSession {
    var date: Date
    var planName: String
    var planID: String?            // preset plan id, if it came from one
    var programID: String?         // set when the session was part of a program
    var programSessionKey: String? // e.g. "w2-s1"
    var minutes: Int
    var blocksCompleted: Int
    var blocksTotal: Int
    var drillIDs: [String]
    var notes: String

    init(date: Date = .now, planName: String, planID: String? = nil, programID: String? = nil,
         programSessionKey: String? = nil, minutes: Int, blocksCompleted: Int, blocksTotal: Int,
         drillIDs: [String], notes: String = "") {
        self.date = date
        self.planName = planName
        self.planID = planID
        self.programID = programID
        self.programSessionKey = programSessionKey
        self.minutes = minutes
        self.blocksCompleted = blocksCompleted
        self.blocksTotal = blocksTotal
        self.drillIDs = drillIDs
        self.notes = notes
    }
}

/// A practice plan you built yourself.
@Model
final class CustomPlan {
    var name: String
    var createdAt: Date
    var blocksData: Data

    init(name: String, blocks: [PlanBlock], createdAt: Date = .now) {
        self.name = name
        self.createdAt = createdAt
        self.blocksData = (try? JSONEncoder().encode(blocks)) ?? Data("[]".utf8)
    }

    var blocks: [PlanBlock] {
        get { (try? JSONDecoder().decode([PlanBlock].self, from: blocksData)) ?? [] }
        set { blocksData = (try? JSONEncoder().encode(newValue)) ?? blocksData }
    }

    /// As a plan the session runner can play. The id is stable for this saved plan.
    var asPlan: PracticePlan {
        PracticePlan(id: "custom-\(Int(createdAt.timeIntervalSince1970))", name: name,
                     summary: "Your plan", place: "Anywhere", blocks: blocks)
    }
}

/// You following a multi-week program.
@Model
final class ProgramEnrollment {
    var programID: String
    var startDate: Date
    var completedKeys: [String]
    var active: Bool

    init(programID: String, startDate: Date = .now) {
        self.programID = programID
        self.startDate = startDate
        self.completedKeys = []
        self.active = true
    }

    static func key(week: Int, session: Int) -> String { "w\(week + 1)-s\(session + 1)" }

    /// The next session not yet done, in program order.
    func next(in program: PracticeProgram) -> (week: Int, session: Int, planID: String)? {
        for (w, week) in program.weeks.enumerated() {
            for (s, planID) in week.sessions.enumerated() where !completedKeys.contains(Self.key(week: w, session: s)) {
                return (w, s, planID)
            }
        }
        return nil
    }

    func progress(in program: PracticeProgram) -> Double {
        program.sessionCount == 0 ? 0 : Double(completedKeys.count) / Double(program.sessionCount)
    }
}

/// "1 drill", "4 drills".
func drillCount(_ n: Int) -> String { n == 1 ? "1 drill" : "\(n) drills" }
