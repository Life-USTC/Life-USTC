//
//  Homework.swift
//  Life@USTC
//
//  Created by TianKai Ma on 2023/12/1.
//

import Foundation
import SwiftData
import SwiftUI

@Model
final class Homework {
    var title: String
    var courseName: String
    var dueDate: Date

    var color: Color {
        Color.fromSeed(courseName)
    }

    func deadlinePassed(at date: Date) -> Bool {
        dueDate <= date
    }

    func daysLeft(at date: Date) -> Int {
        ProductCalendar.calendar.dateComponents(
            [.day], from: ProductCalendar.dayStart(date), to: ProductCalendar.dayStart(dueDate)
        ).day ?? 0
    }

    func deadlineLabel(locale: Locale) -> String {
        dueDate.formatted(Date.FormatStyle(
            date: .abbreviated, time: .shortened, locale: locale,
            calendar: ProductCalendar.calendar, timeZone: ProductCalendar.timeZone
        ))
    }

    init(
        title: String,
        courseName: String,
        dueDate: Date
    ) {
        self.title = title
        self.courseName = courseName
        self.dueDate = dueDate
    }
}

extension Homework {
    static func update() async throws {
        try await SchoolSystem.current.updateHomework()
    }
}

/// The SwiftData query returns ascending deadlines. Split once so a deadline
/// crossed during rendering cannot place the same assignment in both groups.
struct HomeworkSchedule {
    let rows: [Homework]
    let nextUpdate: Date?

    init(sortedByDeadline assignments: [Homework], at date: Date) {
        let first = assignments.firstIndex { !$0.deadlinePassed(at: date) } ?? assignments.endIndex
        let upcoming = assignments[first...]
        rows = Array(upcoming) + assignments[..<first].reversed()
        nextUpdate = upcoming.first.map {
            min($0.dueDate, ProductCalendar.dayRange(containing: date).upperBound)
        }
    }
}
