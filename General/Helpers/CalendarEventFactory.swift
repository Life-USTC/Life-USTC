import CoreLocation
import EventKit
import SwiftData
import SwiftUI

extension EKEventStore {
    static var shared: EKEventStore = EKEventStore()
}

enum CalendarEventFactory {
    static func fromLecture(
        _ lecture: Lecture,
        in store: EKEventStore = .shared
    ) async throws -> EKEvent {
        let event = EKEvent(eventStore: store)
        event.title = lecture.name
        event.startDate = lecture.startDate
        event.endDate = lecture.endDate

        try await applyLocation(lecture.location, to: event)

        return event
    }

    static func fromExam(
        _ exam: Exam,
        in store: EKEventStore = .shared
    ) async throws -> EKEvent {
        let event = EKEvent(eventStore: store)
        event.title = exam.courseName + " " + exam.typeName
        try applySchedule(of: exam, to: event)

        try await applyLocation(exam.detailLocation, to: event)

        return event
    }

    static func applySchedule(of exam: Exam, to event: EKEvent) throws {
        if let start = exam.publishedStart, let end = exam.publishedEnd {
            event.timeZone = ProductCalendar.timeZone
            event.startDate = start
            event.endDate = end
            event.notes = exam.detailText
        } else {
            guard let day = ProductCalendar.dayForExport(containing: exam.startDate, in: .current) else {
                throw CocoaError(.formatting)
            }
            // EventKit includes the end's local calendar day when an event is all-day.
            event.timeZone = nil
            event.isAllDay = true
            event.startDate = day.start
            event.endDate = day.end.addingTimeInterval(-1)
            event.notes = [exam.clock.displayText, exam.detailText].filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    static func fromLectures(
        _ lectures: [Lecture],
        in store: EKEventStore = .shared
    ) async throws -> [EKEvent] {
        return try await lectures.asyncMap {
            try await fromLecture($0, in: store)
        }
    }

    static func fromExams(
        _ exams: [Exam],
        in store: EKEventStore = .shared
    ) async throws -> [EKEvent] {
        return try await exams.asyncMap {
            try await fromExam($0, in: store)
        }
    }

    private static func applyLocation(_ locationName: String, to event: EKEvent) async throws {
        let geoLocations: [GeoLocation] = try await [GeoLocation].refresh()

        let geoLocation = geoLocations.first {
            locationName.hasPrefix($0.name)
        }

        if let geoLocation {
            let ekLocation = EKStructuredLocation(title: locationName)
            ekLocation.geoLocation = CLLocation(
                latitude: geoLocation.latitude,
                longitude: geoLocation.longitude
            )
            event.structuredLocation = ekLocation
        } else {
            event.location = locationName
        }
    }
}

extension Sequence {
    func asyncMap<T>(
        _ transform: (Element) async throws -> T
    ) async rethrows -> [T] {
        var values = [T]()
        for element in self {
            try await values.append(transform(element))
        }
        return values
    }
}
