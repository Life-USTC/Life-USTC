//
//  Score.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2023/1/12.
//

import Foundation
import SwiftData

@Model
final class ScoreEntry {
    var scoreSheet: ScoreSheet?
    var courseName: String
    var courseCode: String

    /// The university section code identifies this entry across grade updates.
    @Attribute(.unique) var lessonCode: String
    var semesterID: String
    var semesterName: String
    var credit: Double

    /// A pass/fail course can have a published result without a grade point.
    var gpa: Double?
    var score: String

    init(
        courseName: String,
        courseCode: String,
        lessonCode: String,
        semesterID: String,
        semesterName: String,
        credit: Double,
        gpa: Double? = nil,
        score: String
    ) {
        self.courseName = courseName
        self.courseCode = courseCode
        self.lessonCode = lessonCode
        self.semesterID = semesterID
        self.semesterName = semesterName
        self.credit = credit
        self.gpa = gpa
        self.score = score
    }
}

extension ScoreEntry: Comparable {
    static func < (lhs: ScoreEntry, rhs: ScoreEntry) -> Bool {
        lhs.lessonCode < rhs.lessonCode
    }
}

@Model
final class ScoreSheet {
    @Attribute(.unique) var uniqueID = 0
    @Relationship(deleteRule: .cascade, inverse: \ScoreEntry.scoreSheet) var entries: [ScoreEntry] = []

    /// Total GPA
    var gpa: Double

    // MARK: - Ranking Information

    var majorRank: Int
    var majorStdCount: Int
    var majorName: String

    var additionalMessage: String?

    init(
        gpa: Double = 0.0,
        majorRank: Int = 0,
        majorStdCount: Int = 0,
        majorName: String = "",
        additionalMessage: String? = nil
    ) {
        self.gpa = gpa
        self.majorRank = majorRank
        self.majorStdCount = majorStdCount
        self.majorName = majorName
        self.additionalMessage = additionalMessage
    }
}

extension ScoreSheet {
    static func update() async throws {
        try await SchoolSystem.current.updateScore()
    }

    struct Term: Identifiable {
        enum ID: Hashable {
            case semester(String)
            case missingID(String)

            var number: Int {
                guard case let .semester(value) = self, let id = Int(value), id > 0 else { return 0 }
                return id
            }
        }

        let id: ID
        var name: String
        let entries: [ScoreEntry]
    }

    /// A term can include rows without a translated name. Use the school ID
    /// for grouping and selection, falling back to names for older cached rows.
    func terms(sortByGPA: Bool) -> [Term] {
        let grouped = Dictionary(grouping: entries) { entry -> Term.ID in
            let id = entry.semesterID.trimmingCharacters(in: .whitespacesAndNewlines)
            if !id.isEmpty { return .semester(id) }
            return .missingID(entry.semesterName.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        var result = grouped.map { key, rows -> Term in
            let labels = rows.map { $0.semesterName.trimmingCharacters(in: .whitespacesAndNewlines) }
            let name: String
            if let label = labels.filter({ !$0.isEmpty }).min() {
                name = label
            } else if case let .semester(id) = key {
                name = "Semester".localized + " " + id
            } else {
                name = "Semester unavailable".localized
            }
            let sorted = rows.sorted { lhs, rhs in
                let left = lhs.gpa ?? 0
                let right = rhs.gpa ?? 0
                if sortByGPA, left != right { return left > right }
                return lhs.lessonCode < rhs.lessonCode
            }
            return Term(id: key, name: name, entries: sorted)
        }
        let counts = Dictionary(grouping: result, by: \.name).mapValues(\.count)
        for index in result.indices {
            let term = result[index]
            guard case let .semester(id) = term.id else { continue }
            if counts[term.name] != 1 {
                result[index].name += " (\(id))"
            }
        }
        return result.sorted { lhs, rhs in
            if lhs.id.number != rhs.id.number { return lhs.id.number > rhs.id.number }
            if lhs.name != rhs.name { return lhs.name < rhs.name }
            return (lhs.entries.first?.lessonCode ?? "") < (rhs.entries.first?.lessonCode ?? "")
        }
    }
}
