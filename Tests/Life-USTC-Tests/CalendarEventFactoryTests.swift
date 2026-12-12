import EventKit
import XCTest
@testable import Life_USTC

final class CalendarEventFactoryTests: XCTestCase {
    func testOneBuildingLookupServesTheWholeExport() async {
        let store = EKEventStore()
        let events = ["Library 101", "Hall A", "Library 203"].map { room in
            let event = EKEvent(eventStore: store)
            event.location = room
            return event
        }
        var requests = 0
        await CalendarEventFactory.addCoordinates(to: events) {
            requests += 1
            return [GeoLocation(name: "Library", latitude: 31.83, longitude: 117.28)]
        }
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(events[0].structuredLocation?.title, "Library 101")
        XCTAssertEqual(events[1].location, "Hall A")
        XCTAssertEqual(events[2].structuredLocation?.title, "Library 203")
    }

    func testOfflineOrUnknownLocationsRetainTextWithoutBlockingExport() async {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        await CalendarEventFactory.addCoordinates(to: [event]) {
            XCTFail("No location needs no lookup")
            return []
        }
        event.location = "East 401"
        await CalendarEventFactory.addCoordinates(to: [event]) {
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertEqual(event.location, "East 401")
    }
}
