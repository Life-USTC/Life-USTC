//
//  Score.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2023/1/12.
//

import SwiftData
import SwiftUI

/// Store score for one course
@Model
final class ScoreEntry {
    var scoreSheet: ScoreSheet?

    // MARK: - Information about the course itself

    /// - Important:
    /// You are supposed to localize this, see documents on localization.
    var courseName: String

    /// Code that could be reused/shared, like MATH10001
    ///
    /// - Important:
    /// Shown on UI, please set a limit to length.
    var courseCode: String

    /// Code to indicate which exact lesson the student is taking, like MATH10001.01
    ///
    /// - Description:
    /// When user receives upgrade on this course, the server will get notified,
    /// which would then notify other users who haven't checked their score.
    /// So make sure that this is identically provided on Score & Course.
    ///
    /// - Important:
    /// Avoid using `.` as `semesterID.lessonCode` is used to notify user.
    @Attribute(.unique) var lessonCode: String

    /// Used to group semesters, smaller id comes first in time
    ///
    /// - Description:
    /// In USTC, this looks like this (you don't have to match this), however you do have to match with the IDs you provide in Course.
    /// 221: 2021 Fall
    /// 241: 2022 Spring
    var semesterID: String

    /// - Important: Shown on UI
    var semesterName: String

    // MARK: - Information about the score

    /// How much the course is valued, like 2.0 / 0.5
    var credit: Double

    /// Provide nil for a pass/fail only score
    var gpa: Double?

    /// The given grade, for example 95 / 61, or Passed/Failed
    ///
    /// - Important:
    /// Shown on UI
    ///
    /// - Description:
    /// ## UI apperance
    /// If this is identical to GPA, or other reason you don't want to present on UI, simply leave empty.
    ///
    /// ## Localizations
    /// Some notations are localized, such as 通过 <=> Passed, 未通过 <=>Failed
    /// Meaning that you don't have to localization on your own
    /// Try convert to this standard, or file issue on GitHub.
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
