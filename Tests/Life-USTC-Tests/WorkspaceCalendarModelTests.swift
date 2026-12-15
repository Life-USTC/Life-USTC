import XCTest
@testable import Life_USTC

final class WorkspaceCalendarModelTests: XCTestCase {
    private var client: ServerClient!

    override func setUp() {
        MockURLProtocol.reset()
        let tokens = MockTokenStore()
        tokens.accessToken = "calendar-owner"
        client = ServerClient(configuration: .init(
            baseURL: URL(string: "https://calendar.example")!,
            session: MockURLProtocol.mockSession(), tokenStore: tokens
        ))
    }

    override func tearDown() {
        MockURLProtocol.reset()
        client = nil
    }

    @MainActor
    func testSundayWeekRequestsAndDisplaysSundayThroughSaturday() async throws {
        let model = ServerWorkspaceCalendarModel(client: client)
        model.referenceDate = YoungCalendarDate.dateFormatter.date(from: "2026-10-25")!
        MockURLProtocol.stubJSON(calendarPage)

        await model.load()

        XCTAssertEqual(model.agendaDays.map { YoungCalendarDate.dateString($0.date) }, [
            "2026-10-25", "2026-10-26", "2026-10-27", "2026-10-28", "2026-10-29", "2026-10-30", "2026-10-31",
        ])
        let request = try XCTUnwrap(MockURLProtocol.capturedRequests.first)
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.path, "/api/workspace/calendar/events")
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(query["dateFrom"], "2026-10-25")
        XCTAssertEqual(query["dateTo"], "2026-10-31")

        model.navigate(-1)
        XCTAssertEqual(model.range.map { YoungCalendarDate.dateString($0.start) }, "2026-10-18")
        model.navigate(1)
        XCTAssertEqual(model.range.map { YoungCalendarDate.dateString($0.start) }, "2026-10-25")
    }

    @MainActor
    func testExamAgendaSeparatesMidnightAnchorsFromPublishedTimesAndOvernightEnds() async throws {
        func exam(_ id: String, at: String, hasTime: Bool, end: String? = nil) -> [String: Any] {
            var item: [String: Any] = [
                "id": id, "type": "exam", "title": "Calculus", "url": "/workspace/exams",
                "sectionCode": "MATH.01", "at": at, "hasTime": hasTime,
            ]
            item["endsAt"] = end
            return item
        }
        let midnight = "2026-10-26T00:00:00+08:00"
        let late = "2026-10-25T23:30:00+08:00"
        let items = [
            exam("date", at: midnight, hasTime: false),
            exam("end", at: midnight, hasTime: false, end: "2026-10-26T11:30:00+08:00"),
            exam("start", at: midnight, hasTime: true),
            exam("overnight", at: late, hasTime: true, end: "2026-10-26T00:30:00+08:00"),
            exam("exact", at: late, hasTime: true, end: midnight),
        ]
        let model = ServerWorkspaceCalendarModel(client: client)
        model.referenceDate = try XCTUnwrap(YoungCalendarDate.dateFormatter.date(from: "2026-10-25"))
        MockURLProtocol.stubJSON([
            "data": items,
            "pagination": ["page": 1, "pageSize": 100, "total": items.count, "totalPages": 1],
        ])
        await model.load()

        let days = model.agendaDays
        XCTAssertEqual(days.first?.events.map(\.id), ["exact", "overnight"])
        XCTAssertEqual(days.dropFirst().first?.events.map(\.id), ["overnight", "date", "end", "start"])
        let byID = Dictionary(uniqueKeysWithValues: model.events.map { ($0.id, $0) })
        XCTAssertNil(byID["date"]?.agendaTimeLabel)
        XCTAssertEqual(byID["date"]?.sectionCode, "MATH.01")
        XCTAssertEqual(byID["end"]?.agendaTimeLabel, String(format: "Ends %@".localized, "2026-10-26 11:30"))
        XCTAssertEqual(byID["start"]?.agendaTimeLabel, "2026-10-26 00:00")
        XCTAssertEqual(byID["overnight"]?.agendaTimeLabel, "2026-10-25 23:30 – 2026-10-26 00:30")
        XCTAssertEqual(byID["exact"]?.agendaTimeLabel, "2026-10-25 23:30 – 2026-10-26 00:00")
    }

    @MainActor
    func testRetryKeepsSamePeriodButNeverShowsPreviousPeriodAfterNavigation() async {
        let model = ServerWorkspaceCalendarModel(client: client)
        MockURLProtocol.stubJSON(calendarPage)
        await model.load()
        XCTAssertEqual(model.events.map(\.id), ["schedule-1"])

        MockURLProtocol.stubJSON(["error": "Calendar unavailable"], statusCode: 503)
        await model.load()
        XCTAssertEqual(model.events.map(\.id), ["schedule-1"])
        XCTAssertNotNil(model.error)

        model.referenceDate = YoungCalendarDate.advance(model.referenceDate, mode: .week)
        XCTAssertTrue(model.events.isEmpty)
        await model.load()
        XCTAssertTrue(model.events.isEmpty)
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.isLoading)

        MockURLProtocol.stubJSON(calendarPage)
        await model.load()
        XCTAssertEqual(model.events.count, 1)
        XCTAssertNil(model.error)
    }

    @MainActor
    func testSessionChangesImmediatelyHideCachedEvents() async throws {
        let model = ServerWorkspaceCalendarModel(client: client)
        MockURLProtocol.stubJSON(calendarPage)
        await model.load()
        XCTAssertEqual(model.events.count, 1)

        let authorization = try JSONDecoder().decode(OAuthTokenResponse.self, from:
            Data(#"{"access_token":"second-owner","token_type":"Bearer"}"#.utf8))
        try client.acceptAuthorization(authorization, expectedRevision: client.sessionRevision)
        XCTAssertTrue(model.events.isEmpty)
        await model.load()
        XCTAssertEqual(model.events.count, 1)

        client.clearTokens()
        XCTAssertTrue(model.events.isEmpty)
    }

    @MainActor
    func testSignOutDuringRefreshRemovesCachedEventsAndRejectsLateResponse() async throws {
        let model = ServerWorkspaceCalendarModel(client: client)
        MockURLProtocol.stubJSON(calendarPage)
        await model.load()
        XCTAssertEqual(model.events.count, 1)
        let client = self.client!
        let data = try JSONSerialization.data(withJSONObject: calendarPage)
        MockURLProtocol.requestHandler = { request in
            client.clearTokens()
            return (HTTPURLResponse(url: request.url!, statusCode: 200,
                                    httpVersion: nil, headerFields: nil)!, data)
        }
        await model.load()
        XCTAssertTrue(model.events.isEmpty)
        XCTAssertNil(model.error)
        XCTAssertFalse(model.isLoading)
        let requestCount = MockURLProtocol.capturedRequests.count
        await model.load()
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, requestCount)
    }

    private var calendarPage: [String: Any] {
        [
            "data": [["id": "schedule-1", "type": "schedule", "title": "Calculus",
                      "at": "2026-10-23T08:15:00+08:00", "endsAt": "2026-10-23T09:45:00+08:00",
                      "url": "/catalog/sections/42", "target": ["kind": "section", "id": "42"]]],
            "pagination": ["page": 1, "pageSize": 100, "total": 1, "totalPages": 1],
        ]
    }
}
