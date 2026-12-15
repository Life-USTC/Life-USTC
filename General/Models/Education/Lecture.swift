//
//  Lecture.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/8/17.
//

import EventKit
import SwiftData
import SwiftUI

@Model
final class Lecture {
    var course: Course?

    var startDate: Date
    var endDate: Date
    var name: String
    var location: String = ""
    var teacherName: String = ""
    var periods: Double = 0
    var additionalInfo: [String: String] = [:]
    var startIndex: Int?
    var endIndex: Int?

    var color: Color { course?.color ?? .accentColor }

    init(
        startDate: Date,
        endDate: Date,
        name: String,
        location: String = "",
        teacherName: String = "",
        periods: Double = 0,
        additionalInfo: [String: String] = [:],
        startIndex: Int? = nil,
        endIndex: Int? = nil
    ) {
        self.startDate = startDate
        self.endDate = endDate
        self.name = name
        self.location = location
        self.teacherName = teacherName
        self.periods = periods
        self.additionalInfo = additionalInfo
        self.startIndex = startIndex
        self.endIndex = endIndex
    }
}

extension EKEvent {
    convenience init(
        _ lecture: Lecture,
        in store: EKEventStore = EKEventStore()
    ) {
        self.init(eventStore: store)

        self.title = lecture.name
        self.startDate = lecture.startDate
        self.endDate = lecture.endDate
        self.location = lecture.location
    }
}

extension Lecture: Comparable {
    static func < (lhs: Lecture, rhs: Lecture) -> Bool {
        lhs.startDate < rhs.startDate
    }
}

extension Lecture {
    static func scheduled(startingIn interval: Range<Date>) -> FetchDescriptor<Lecture> {
        let start = interval.lowerBound
        let end = interval.upperBound
        return FetchDescriptor<Lecture>(
            predicate: #Predicate { start <= $0.startDate && $0.startDate < end },
            sortBy: [SortDescriptor(\Lecture.startDate)]
        )
    }

    var gridPeriods: ClosedRange<Int> {
        USTCTeachingPeriods.placement(start: startDate, end: endDate, first: startIndex, last: endIndex)
    }

    func timeRangeLabel(locale: Locale, separator: String = " – ") -> String {
        let start = ProductCalendar.clockLabel(for: startDate)
        let end = ProductCalendar.clockLabel(for: endDate)
        if ProductCalendar.dayRange(containing: startDate).contains(endDate) {
            return "\(start)\(separator)\(end)"
        }
        let day = ProductCalendar.shortDayLabel(for: endDate, locale: locale)
        return "\(start)\(separator)\(day) \(end)"
    }

    func spokenSummary(locale: Locale) -> String {
        let day = ProductCalendar.shortDayLabel(for: startDate, locale: locale, includingWeekday: true)
        return [name, day, timeRangeLabel(locale: locale), location, teacherName]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}

extension [Lecture] {
    func staged(at now: Date = .now) -> [Lecture] {
        let ordered = sorted()
        return ordered.filter { $0.endDate > now }
            + ordered.reversed().filter { $0.endDate <= now }
    }
}
