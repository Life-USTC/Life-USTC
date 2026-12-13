import CoreLocation
import EventKit

enum CalendarEventFactory {
    static func fromExam(_ exam: Exam, in store: EKEventStore) throws -> EKEvent {
        let event = EKEvent(eventStore: store)
        event.title = exam.courseName + " " + exam.typeName
        try applySchedule(of: exam, to: event)
        event.location = exam.detailLocation.trimmingCharacters(in: .whitespacesAndNewlines)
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

    /// Coordinates are optional. Keep the original room text when the catalog is offline.
    static func addCoordinates(
        to events: [EKEvent],
        load: () async throws -> [GeoLocation] = { try await [GeoLocation].refresh() }
    ) async {
        guard events.contains(where: { $0.location?.isEmpty == false }),
              let buildings = try? await load() else { return }
        for event in events {
            guard let room = event.location,
                  let building = buildings.first(where: { !$0.name.isEmpty && room.hasPrefix($0.name) }) else {
                continue
            }
            let location = EKStructuredLocation(title: room)
            location.geoLocation = CLLocation(latitude: building.latitude, longitude: building.longitude)
            event.structuredLocation = location
        }
    }
}
