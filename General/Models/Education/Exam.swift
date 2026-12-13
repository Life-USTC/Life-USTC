//
//  Exam.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2023/1/11.
//

import SwiftData
import SwiftUI
import WidgetKit

@Model
final class Exam {
    var lessonCode: String
    var courseName: String

    var typeName: String
    // SwiftData sorts on the campus day when there is no start time.
    // endDate is the completion boundary used by both widgets.
    var startDate: Date
    var endDate: Date
    // Older stores used midnight for both unknown and published times. Keep
    // ambiguous values unpublished until the next sync supplies explicit flags.
    var hasStartTime: Bool?
    var hasEndTime: Bool?
    var classRoomName: String
    var classRoomBuildingName: String
    var classRoomDistrict: String
    var detailText: String

    var color: Color {
        Color.fromSeed(courseName)
    }

    init(
        lessonCode: String,
        courseName: String,
        typeName: String,
        startDate: Date,
        endDate: Date,
        hasStartTime: Bool = true,
        hasEndTime: Bool = true,
        classRoomName: String,
        classRoomBuildingName: String,
        classRoomDistrict: String,
        description: String
    ) {
        self.lessonCode = lessonCode
        self.courseName = courseName
        self.typeName = typeName
        self.startDate = startDate
        self.endDate = endDate
        self.hasStartTime = hasStartTime
        self.hasEndTime = hasEndTime
        self.classRoomName = classRoomName
        self.classRoomBuildingName = classRoomBuildingName
        self.classRoomDistrict = classRoomDistrict
        self.detailText = description
    }
}

extension Exam: Comparable {
    static func < (lhs: Exam, rhs: Exam) -> Bool {
        lhs.startDate < rhs.startDate
    }
}

extension Exam {
    /// Full location string combining district, building, and room
    var detailLocation: String {
        [classRoomDistrict, classRoomBuildingName, classRoomName].filter { !$0.isEmpty }.joined(separator: " ")
    }

    var publishedStart: Date? {
        guard hasStartTime ?? (startDate != ProductCalendar.dayStart(startDate)) else { return nil }
        return startDate
    }

    var publishedEnd: Date? {
        guard hasEndTime ?? (endDate != ProductCalendar.dayStart(endDate)) else { return nil }
        // Previous caches placed both ends of an overnight exam on the same day.
        return endDate < startDate ? ProductCalendar.addingDays(1, to: endDate) : endDate
    }

    var clock: CampusTimeRange { CampusTimeRange(startDate: publishedStart, endDate: publishedEnd) }

    func isFinished(at now: Date) -> Bool {
        let completion = hasEndTime == nil ? clock.completion(on: startDate) : endDate
        return completion <= now
    }

    func daysLeft(at date: Date) -> Int {
        ProductCalendar.calendar.dateComponents(
            [.day], from: ProductCalendar.dayStart(date), to: ProductCalendar.dayStart(startDate)
        ).day ?? 0
    }
}

extension [Exam] {
    /// Sorts exams so that unfinished ones appear first (chronological).
    /// If showFinishedExams is true, finished ones appear last (reverse chronological).
    func staged(
        showFinishedExams: Bool = true, at now: Date = .now, showLast words: [String] = []
    ) -> [Exam] {
        var upcoming: [Exam] = []
        var finished: [Exam] = []
        for exam in self {
            if !exam.isFinished(at: now) {
                upcoming.append(exam)
            } else if showFinishedExams {
                finished.append(exam)
            }
        }

        let next = ExamOrder.showLast(words, in: upcoming.sorted(), courseName: \.courseName)
        let past = ExamOrder.showLast(words, in: finished.sorted(by: >), courseName: \.courseName)
        return next + past
    }
}

enum ExamOrder {
    static let preferenceKey = "hiddenExamName"

    /// Keep the original order within each group, even if several keywords match.
    static func showLast<T>(_ words: [String], in exams: [T], courseName: (T) -> String) -> [T] {
        let words = words.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !words.isEmpty else { return exams }
        var first: [T] = []
        var last: [T] = []
        for exam in exams {
            let title = courseName(exam)
            if words.contains(where: { title.contains($0) }) {
                last.append(exam)
            } else {
                first.append(exam)
            }
        }
        return first + last
    }
}

extension Exam {
    static func update() async throws {
        try await SchoolSystem.current.updateExam()
        reloadWidgets()
    }

    static func reloadWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: ExamWidgetKind.list)
        WidgetCenter.shared.reloadTimelines(ofKind: ExamWidgetKind.next)
    }
}

enum ExamWidgetKind {
    static let list = "ExamWidget"
    static let next = "ExamNextWidget"
}
