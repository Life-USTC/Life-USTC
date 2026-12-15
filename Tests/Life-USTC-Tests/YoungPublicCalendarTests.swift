import XCTest
@testable import Life_USTC

final class YoungPublicCalendarTests: XCTestCase {
    func testPublicAndPersonalWeeksBothStartSunday() {
        let sunday = YoungCalendarDate.dateFormatter.date(from: "2026-10-25")!
        let publicWeek = YoungPublicCalendarDate.range(for: .week, date: sunday)
        XCTAssertEqual(YoungCalendarDate.dateString(publicWeek.start), "2026-10-25")
        XCTAssertEqual(YoungCalendarDate.dateString(publicWeek.end), "2026-10-31")
        XCTAssertEqual(publicWeek.days.count, 7)
        XCTAssertEqual(YoungCalendarDate.range(for: .week, date: sunday).from, "2026-10-25")
        XCTAssertEqual(YoungCalendarDate.range(for: .week, date: sunday).to, "2026-10-31")
    }

    func testMonthGridAlignsSundayAndCoversLeapFebruary() {
        let date = YoungCalendarDate.dateFormatter.date(from: "2028-02-16")!
        let days = YoungPublicCalendarDate.monthGrid(for: date).map(YoungCalendarDate.dateString)
        XCTAssertEqual(days.count, 35)
        XCTAssertEqual(days.first, "2028-01-30")
        XCTAssertEqual(days.last, "2028-03-04")
        XCTAssertTrue(days.contains("2028-02-29"))
        let range = YoungPublicCalendarDate.range(for: .month, date: date)
        XCTAssertEqual(YoungCalendarDate.dateString(range.start), "2028-02-01")
        XCTAssertEqual(YoungCalendarDate.dateString(range.end), "2028-02-29")
    }

    func testPublicDayUsesShanghaiMidnight() {
        let date = ISO8601DateFormatter().date(from: "2026-10-24T16:30:00Z")!
        let range = YoungPublicCalendarDate.range(for: .day, date: date)
        XCTAssertEqual(YoungCalendarDate.dateString(range.start), "2026-10-25")
        XCTAssertEqual(range.days.count, 1)
    }

    @MainActor
    func testSelectionOnlyChangesRequestWhenItsCalendarQueryChanges() throws {
        let model = YoungActivityCalendarModel()
        model.mode = .month
        model.referenceDate = try XCTUnwrap(YoungCalendarDate.dateFormatter.date(from: "2028-02-16"))
        let february = model.requestID
        let grid = model.monthGridDates
        let personal = ServerWorkspaceCalendarModel()
        personal.rangeOverride = YoungPublicCalendarDate.range(for: model.mode, date: model.referenceDate)
        XCTAssertEqual(model.periodID, "2028-02-01/2028-02-29")
        model.referenceDate = try XCTUnwrap(YoungCalendarDate.dateFormatter.date(from: "2028-02-29"))
        XCTAssertEqual(model.requestID, february)
        XCTAssertEqual(model.periodID, personal.rangeOverride?.periodID)
        model.basis = .registration
        XCTAssertNotEqual(model.requestID, february)
        XCTAssertEqual(model.periodID, "2028-02-01/2028-02-29")
        model.basis = .activity
        model.referenceDate = try XCTUnwrap(grid.first)
        XCTAssertNotEqual(model.requestID, february)
        XCTAssertEqual(model.periodID, "2028-01-01/2028-01-31")
        model.referenceDate = try XCTUnwrap(grid.last)
        XCTAssertNotEqual(model.requestID, february)
        XCTAssertEqual(model.periodID, "2028-03-01/2028-03-31")

        let march = model.requestID
        model.mode = .week
        let week = model.requestID
        XCTAssertNotEqual(week, march)
        XCTAssertEqual(model.periodID, "2028-02-27/2028-03-04")
        model.referenceDate = try XCTUnwrap(YoungCalendarDate.dateFormatter.date(from: "2028-02-27"))
        XCTAssertEqual(model.requestID, week)
        model.referenceDate = try XCTUnwrap(YoungCalendarDate.dateFormatter.date(from: "2028-03-05"))
        XCTAssertNotEqual(model.requestID, week)
        model.mode = .day
        let day = model.requestID
        model.referenceDate = try XCTUnwrap(ISO8601DateFormatter().date(from: "2028-03-05T16:00:00Z"))
        XCTAssertNotEqual(model.requestID, day)
        XCTAssertEqual(model.periodID, "2028-03-06/2028-03-06")
    }

    @MainActor
    func testMonthMarkersMatchAgendaStartDaysForBothTimeBases() throws {
        let model = YoungActivityCalendarModel()
        model.mode = .month
        model.referenceDate = try XCTUnwrap(YoungCalendarDate.dateFormatter.date(from: "2026-10-25"))
        model.pages.events = try [
            event("multi", start: "2026-10-24T16:00:00Z", end: "2026-10-26T07:00:00Z",
                  registration: "2026-10-23T15:59:59Z"),
            event("same", start: "2026-10-25T09:00:00+08:00"),
            event("missing", start: nil, end: "2026-10-27T10:00:00+08:00")
        ]
        for basis in YoungEventTimeBasis.allCases {
            model.basis = basis
            let markedDays = model.markedDays
            XCTAssertEqual(markedDays.map(YoungCalendarDate.dateString), [basis == .activity ? "2026-10-25" : "2026-10-23"])
            for day in model.monthGridDates {
                XCTAssertEqual(markedDays.contains(day), !model.events(on: day).isEmpty)
            }
        }
    }

    func testMonthAndWeekShowStartsWhileDayPlacesContinuingEventsLast() throws {
        let day = YoungCalendarDate.dateFormatter.date(from: "2026-10-25")!
        let events = try [event("ongoing", start: "2026-10-24T12:00:00+08:00", end: "2026-10-26T09:00:00+08:00"),
                          event("ended", start: "2026-10-24T12:00:00+08:00", end: "2026-10-25T00:00:00+08:00"),
                          event("b", start: "2026-10-25T09:00:00+08:00"),
                          event("a", start: "2026-10-25T09:00:00+08:00"),
                          event("unknown", start: nil, end: "2026-10-25T10:00:00+08:00")]
        for mode in [YoungCalendarDisplayMode.week, .month] {
            XCTAssertEqual(YoungFormatting.calendarEvents(events, on: day, mode: mode, basis: .activity).map(\.youngId), ["a", "b"])
        }
        XCTAssertEqual(YoungFormatting.calendarEvents(events, on: day, mode: .day, basis: .activity).map(\.youngId),
                       ["a", "b", "ongoing"])
    }

    func testRegistrationUsesItsOwnStartDay() throws {
        let day = YoungCalendarDate.dateFormatter.date(from: "2026-10-25")!
        let events = try [event("registration", start: "2026-10-28T09:00:00+08:00",
                                registration: "2026-10-25T08:00:00+08:00")]
        XCTAssertTrue(YoungFormatting.calendarEvents(events, on: day, mode: .week, basis: .activity).isEmpty)
        XCTAssertEqual(YoungFormatting.calendarEvents(events, on: day, mode: .week, basis: .registration).map(\.youngId),
                       ["registration"])
    }

    private func event(_ id: String, start: String?, end: String? = nil, registration: String? = nil) throws -> ServerYoungEvent {
        var object: [String: Any] = ["youngId": id, "name": id, "isActive": true,
                                    "upstreamOrganizerIds": [], "upstreamSponsorIds": [], "tagIds": [],
                                    "signupDepartmentIds": [], "allowedAttachmentTypes": []]
        object["startAt"] = start
        object["endAt"] = end
        object["applyStartAt"] = registration
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ServerYoungEvent.self, from: JSONSerialization.data(withJSONObject: object))
    }
}
