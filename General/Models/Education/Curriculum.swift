//
//  Curriculum.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/8/17.
//

import Foundation
import SwiftData
import WidgetKit

@Model
final class Curriculum {
    @Attribute(.unique) var uniqueID = 0
    @Relationship(deleteRule: .cascade, inverse: \Semester.curriculum) var semesters: [Semester] = []

    init() {}
}

extension Curriculum {
    static func update() async throws {
        guard !SwiftDataStack.isPresentingDemo else { return }
        try await SchoolSystem.current.updateCurriculum()
        guard !SwiftDataStack.isPresentingDemo else { return }
        for kind in CurriculumWidgetKind.allCases {
            WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue)
        }
    }
}

enum CurriculumWidgetKind: String, CaseIterable {
    case today = "CurriculumWidget"
    case next = "CurriculumNextWidget"
    case week = "CurriculumWeekWidget"

    static func timelineDates(at now: Date, in context: ModelContext) throws -> [Date] {
        let horizon = ProductCalendar.addingDays(1, to: now)
        let request = FetchDescriptor<Lecture>(
            predicate: #Predicate { $0.endDate > now && $0.startDate <= horizon }
        )
        let changes = try context.fetch(request).flatMap { [$0.startDate, $0.endDate] }
        return ProductCalendar.widgetDates(at: now, changes: changes)
    }

    func descriptor(at date: Date) -> FetchDescriptor<Lecture> {
        if self == .next {
            var next = FetchDescriptor<Lecture>(
                predicate: #Predicate { $0.endDate > date },
                sortBy: [SortDescriptor(\Lecture.startDate)]
            )
            next.fetchLimit = 1
            return next
        }
        let interval = self == .week
            ? ProductCalendar.weekRange(containing: date)
            : ProductCalendar.dayRange(containing: date)
        return Lecture.scheduled(startingIn: interval)
    }
}
