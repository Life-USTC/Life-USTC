import CoreLocation
import EventKit

enum CalendarEventFactory {
    static func fromExam(_ exam: Exam, in store: EKEventStore) -> EKEvent {
        let event = EKEvent(eventStore: store)
        event.title = exam.courseName + " " + exam.typeName
        event.notes = exam.detailText
        event.startDate = exam.startDate
        event.endDate = exam.endDate
        event.location = exam.detailLocation.trimmingCharacters(in: .whitespacesAndNewlines)
        return event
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
