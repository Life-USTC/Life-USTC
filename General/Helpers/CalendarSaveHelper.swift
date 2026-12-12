import EventKit
import SwiftData
import SwiftUI

@MainActor
enum CalendarSaveHelper {
    private static var saving = false

    static func save(_ export: CalendarExport) async throws {
        guard !saving else { throw CalendarExportError.inProgress }
        saving = true
        defer { saving = false }

        // Uncommitted writes must never reach another export or another EventKit client.
        let store = EKEventStore()
        let context = SwiftDataStack.modelContext
        let events: [EKEvent]
        let title: String
        switch export {
        case .curriculum:
            title = "Curriculum".localized
            events = try context.fetch(FetchDescriptor<Lecture>()).map { EKEvent($0, in: store) }
        case .exams:
            title = "Exams".localized
            events = try context.fetch(FetchDescriptor<Exam>()).map {
                try CalendarEventFactory.fromExam($0, in: store)
            }
        }
        try await export.replace(itemCount: events.count, authorize: {
            switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess: return true
            case .denied, .restricted: return false
            default: return try await store.requestFullAccessToEvents()
            }
        }) { previous in
            await CalendarEventFactory.addCoordinates(to: events)
            try Task.checkCancellation()
            return try commit(events, to: store, title: title, replacing: previous)
        }
    }

    private static func commit(
        _ events: [EKEvent],
        to store: EKEventStore,
        title: String,
        replacing previous: CalendarExport.Receipt?
    ) throws -> CalendarExport.Receipt {
        let calendar: EKCalendar
        let oldEvents: [EKEvent]
        if let previous, let existing = store.calendar(withIdentifier: previous.calendarID) {
            guard existing.allowsContentModifications else { throw CalendarExportError.notWritable }
            calendar = existing
            oldEvents = previous.existingItems(
                fetch: { store.calendarItem(withIdentifier: $0) as? EKEvent },
                calendarIDOf: { $0.calendar?.calendarIdentifier }
            )
        } else {
            guard let source = store.defaultCalendarForNewEvents?.source else {
                throw CalendarExportError.notWritable
            }
            calendar = EKCalendar(for: .event, eventStore: store)
            calendar.title = "Life@USTC · \(title)"
            calendar.cgColor = Color.accentColor.cgColor
            calendar.source = source
            try store.saveCalendar(calendar, commit: false)
            oldEvents = []
        }

        for event in events {
            event.calendar = calendar
            if event.isAllDay, calendar.supportedEventAvailabilities.contains(.free) {
                event.availability = .free
            }
            try store.save(event, span: .thisEvent, commit: false)
        }
        for event in oldEvents {
            try store.remove(event, span: .thisEvent, commit: false)
        }
        try store.commit()
        return CalendarExport.Receipt(
            calendarID: calendar.calendarIdentifier,
            itemIDs: Set(events.map(\.calendarItemIdentifier))
        )
    }
}
