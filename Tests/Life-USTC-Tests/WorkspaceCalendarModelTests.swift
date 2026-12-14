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
    func testOnlyAConfirmedEmptyWeekCanShowEmptyDays() async {
        let model = ServerWorkspaceCalendarModel(client: client)
        XCTAssertFalse(model.hasSnapshot)
        MockURLProtocol.stubJSON(["error": "Calendar unavailable"], statusCode: 503)
        await model.load()
        XCTAssertFalse(model.hasSnapshot)
        XCTAssertNotNil(model.error)

        for pages in [0, 1] {
            MockURLProtocol.stubJSON(["data": [], "pagination": ["page": 1, "pageSize": 100,
                                                                  "total": 0, "totalPages": pages]])
            await model.load()
            XCTAssertTrue(model.hasSnapshot)
            XCTAssertNil(model.error)
            XCTAssertEqual(model.agendaDays.count, 7)
            XCTAssertTrue(model.agendaDays.allSatisfy { $0.events.isEmpty })

            MockURLProtocol.stubJSON(["error": "Calendar unavailable"], statusCode: 503)
            await model.load()
            XCTAssertTrue(model.hasSnapshot)
            XCTAssertNotNil(model.error)
            model.navigate(1)
            XCTAssertFalse(model.hasSnapshot)
        }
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

    @MainActor
    func testCalendarUsesTheNewDatesForACorrectedSemesterWithTheSameID() async throws {
        let model = ServerWorkspaceCalendarModel(client: client)
        let revision = client.sessionRevision
        MockURLProtocol.stubJSON(semester(month: "10"))
        await model.loadSemesters()
        model.mode = .semester
        let initial = model.request(for: revision)
        MockURLProtocol.stubJSON(calendarPage)
        await model.load()
        XCTAssertEqual(model.agendaDays.map(\.id), ["2026-10-23"])

        let previousReads = MockURLProtocol.capturedRequests.count
        MockURLProtocol.stubJSON(semester(month: "11"))
        await model.loadSemesters(refreshEvents: true)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, previousReads + 1)
        XCTAssertEqual(model.selectedSemesterID, 7)
        XCTAssertNotEqual(model.request(for: revision), initial)
        XCTAssertTrue(model.events.isEmpty)
        XCTAssertTrue(model.agendaDays.isEmpty)

        MockURLProtocol.stubJSON(["data": [], "pagination": ["page": 1, "pageSize": 100, "total": 0, "totalPages": 1]])
        await model.load()
        let url = try XCTUnwrap(MockURLProtocol.capturedRequests.last?.url)
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.first { $0.name == "dateFrom" }?.value, "2026-11-01")
        XCTAssertEqual(items.first { $0.name == "dateTo" }?.value, "2026-11-28")
        XCTAssertNil(model.error)
    }

    @MainActor
    func testSemesterSelectionUsesWholeCampusDaysEvenWhenThePublishedBoundaryIsEightAM() async throws {
        let model = ServerWorkspaceCalendarModel(client: client)
        let start = try XCTUnwrap(ProductCalendar.date(from: "2026-08-30"))
        model.referenceDate = start
        let sections: [[String: Any]] = [
            ["id": 1, "jwId": 42, "code": "MATH.01", "kind": "regular",
             "semester": ["id": 7, "code": "current", "nameCn": "Current semester",
                          "startDate": "2026-08-30T08:00:00+08:00", "endDate": "2027-01-15T08:00:00+08:00"]],
            ["id": 2, "jwId": 43, "code": "MATH.02", "kind": "regular",
             "semester": ["id": 8, "code": "next", "nameCn": "Later semester",
                          "startDate": "2027-02-01T08:00:00+08:00", "endDate": "2027-07-01T08:00:00+08:00"]],
        ]
        MockURLProtocol.stubJSON(["subscription": ["sections": sections]])
        await model.loadSemesters()
        XCTAssertEqual(model.selectedSemesterID, 7)
        model.mode = .semester
        model.selectedSemesterID = 8
        model.selectToday(start)
        XCTAssertEqual(model.mode, .semester)
        XCTAssertEqual(model.selectedSemesterID, 7)
        model.selectToday(try XCTUnwrap(ProductCalendar.date(from: "2027-01-15T23:59:59+08:00")))
        XCTAssertEqual(model.selectedSemesterID, 7)
        model.selectToday(try XCTUnwrap(ProductCalendar.date(from: "2027-01-16")))
        XCTAssertEqual(model.mode, .week)
        XCTAssertNil(model.selectedSemesterID)
    }

    @MainActor
    func testEarlierSemesterResponsesCannotReplaceNewerDatesOrSurfaceAnOldFailure() async throws {
        for status in [200, 503] {
            let model = deferredCalendar()
            defer { DeferredSubscriptionURLProtocol.reset() }
            let first = expectation(description: "First semester read")
            DeferredSubscriptionURLProtocol.onRequest = { _ in first.fulfill() }
            let earlier = Task { await model.loadSemesters() }
            await fulfillment(of: [first], timeout: 2)
            let second = expectation(description: "Second semester read")
            DeferredSubscriptionURLProtocol.onRequest = { _ in second.fulfill() }
            let latest = Task { await model.loadSemesters() }
            await fulfillment(of: [second], timeout: 2)
            let requests = DeferredSubscriptionURLProtocol.requests
            guard requests.count == 2 else {
                earlier.cancel()
                latest.cancel()
                return XCTFail("Expected two pending semester reads")
            }
            try requests[1].complete(semester(month: "11"))
            await latest.value
            try requests[0].complete(semester(month: "10"), statusCode: status)
            await earlier.value
            XCTAssertEqual(model.selectedSemester?.startDate, ProductCalendar.date(from: "2026-11-01"))
            XCTAssertNil(model.semesterError)
        }
    }

    @MainActor
    func testSupersededRefreshCannotStartACalendarReadWhileCurrentSemestersArePending() async throws {
        for status in [200, 503] {
            let model = deferredCalendar()
            defer { DeferredSubscriptionURLProtocol.reset() }
            let first = expectation(description: "Earlier refresh")
            DeferredSubscriptionURLProtocol.onRequest = { _ in first.fulfill() }
            let earlier = Task { await model.loadSemesters(refreshEvents: true) }
            await fulfillment(of: [first], timeout: 2)
            let second = expectation(description: "Current refresh")
            DeferredSubscriptionURLProtocol.onRequest = { _ in second.fulfill() }
            let latest = Task { await model.loadSemesters(refreshEvents: true) }
            await fulfillment(of: [second], timeout: 2)
            let requests = DeferredSubscriptionURLProtocol.requests
            guard requests.count == 2 else {
                earlier.cancel()
                latest.cancel()
                return XCTFail("Expected two pending semester reads")
            }
            DeferredSubscriptionURLProtocol.onRequest = { request in
                XCTFail("The superseded refresh must not start a calendar read")
                try? request.complete(["error": "Unexpected read"], statusCode: 503)
            }
            try requests[0].complete(semester(month: "10"))
            await earlier.value
            XCTAssertEqual(DeferredSubscriptionURLProtocol.requests.count, 2)
            XCTAssertNil(model.error)

            let page = calendarPage
            DeferredSubscriptionURLProtocol.onRequest = { request in
                XCTAssertEqual(request.request.url?.path, "/api/workspace/calendar/events")
                try? request.complete(page)
            }
            try requests[1].complete(semester(month: "11"), statusCode: status)
            await latest.value
            XCTAssertEqual(model.semesterError != nil, status == 503)
            XCTAssertEqual(DeferredSubscriptionURLProtocol.requests.count, 3)
            XCTAssertEqual(model.events.map(\.id), ["schedule-1"])
            XCTAssertNil(model.error)
        }
    }

    @MainActor
    func testSupersededCalendarStopsBeforeAnotherWindowAndLeavesTheNewReadInCharge() async throws {
        let model = deferredCalendar()
        defer { DeferredSubscriptionURLProtocol.reset() }
        model.rangeOverride = ServerCalendarRange(
            start: try XCTUnwrap(ProductCalendar.date(from: "2024-01-01")),
            end: try XCTUnwrap(ProductCalendar.date(from: "2025-01-02"))
        )
        let first = expectation(description: "First window of a long semester")
        DeferredSubscriptionURLProtocol.onRequest = { _ in first.fulfill() }
        let earlier = Task { await model.load() }
        await fulfillment(of: [first], timeout: 2)

        model.rangeOverride = nil
        model.referenceDate = try XCTUnwrap(ProductCalendar.date(from: "2026-10-23"))
        let second = expectation(description: "Current week")
        DeferredSubscriptionURLProtocol.onRequest = { _ in second.fulfill() }
        let latest = Task { await model.load() }
        await fulfillment(of: [second], timeout: 2)
        let cancelled = Task { await model.load() }
        cancelled.cancel()
        await cancelled.value
        DeferredSubscriptionURLProtocol.onRequest = { request in
            XCTFail("The old semester should not request a second window")
            try? request.complete(["error": "Unexpected request"], statusCode: 503)
        }
        let requests = DeferredSubscriptionURLProtocol.requests
        guard requests.count == 2 else {
            earlier.cancel()
            latest.cancel()
            return XCTFail("Expected only the original semester and the current week")
        }
        try requests[0].complete(calendarPage)
        await earlier.value
        XCTAssertTrue(model.isLoading)
        XCTAssertTrue(model.events.isEmpty)
        try requests[1].complete(calendarPage)
        await latest.value
        XCTAssertFalse(model.isLoading)
        XCTAssertNil(model.error)
        XCTAssertEqual(model.events.map(\.id), ["schedule-1"])
        XCTAssertEqual(DeferredSubscriptionURLProtocol.requests.count, 2)
    }

    @MainActor
    private func deferredCalendar() -> ServerWorkspaceCalendarModel {
        let tokens = MockTokenStore()
        tokens.accessToken = "calendar-fixture"
        return ServerWorkspaceCalendarModel(client: ServerClient(configuration: .init(
            baseURL: URL(string: "https://calendar.example")!,
            session: DeferredSubscriptionURLProtocol.session(), tokenStore: tokens
        )))
    }

    @MainActor
    func testIncompleteCalendarWindowsKeepThePreviousSnapshotAndAllowRetry() async throws {
        enum Problem: CaseIterable {
            case wrongPage, wrongPages, tooManyPages, short, overlap, blankID, changedTotal, missingTail, unavailable
        }
        let model = ServerWorkspaceCalendarModel(client: client)
        model.referenceDate = try XCTUnwrap(ProductCalendar.date(from: "2026-10-23"))
        MockURLProtocol.stubJSON(calendarPage)
        await model.load()
        let old = model.events
        XCTAssertEqual(old.map(\.id), ["schedule-1"])

        func stub(_ problem: Problem?) {
            MockURLProtocol.requestHandler = { request in
                let url = try XCTUnwrap(request.url)
                let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
                let page = try XCTUnwrap(items.first { $0.name == "page" }?.value.flatMap(Int.init))
                XCTAssertTrue((1...2).contains(page))
                let total = page == 2 && problem == .changedTotal ? 102 : 101
                var ids = page == 1 ? Array(0..<100) : Array(100..<total)
                if page == 1 && problem == .short { ids.removeLast() }
                if page == 2 && problem == .overlap { ids = [99] }
                if page == 2 && problem == .missingTail { ids = [] }
                let rows = ids.map {
                    ["id": problem == .blankID && $0 == 100 ? " " : "lecture:\($0)", "type": "schedule",
                     "title": "Lecture", "at": "2026-10-23T08:15:00+08:00", "url": "/catalog/sections/42"]
                }
                let body: [String: Any] = ["data": rows, "pagination": [
                    "page": problem == .wrongPage ? 2 : page, "pageSize": 100,
                    "total": problem == .tooManyPages ? 10_000_001 : total,
                    "totalPages": problem == .tooManyPages ? 100_001 : (problem == .wrongPages ? 1 : 2),
                ]]
                let status = page == 2 && problem == .unavailable ? 503 : 200
                return (HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!,
                        try JSONSerialization.data(withJSONObject: body))
            }
        }
        for problem in Problem.allCases {
            let before = MockURLProtocol.capturedRequests.count
            stub(problem)
            await model.load()
            let expected = [Problem.wrongPage, .wrongPages, .tooManyPages, .short].contains(problem) ? 1 : 2
            XCTAssertEqual(MockURLProtocol.capturedRequests.count - before, expected, "\(problem)")
            XCTAssertNotNil(model.error, "\(problem)")
            XCTAssertEqual(model.events, old, "\(problem)")
            XCTAssertFalse(model.isLoading)
        }
        stub(nil)
        await model.load()
        XCTAssertNil(model.error)
        XCTAssertEqual(Set(model.events.map(\.id)), Set((0...100).map { "lecture:\($0)" }))
    }

    private func semester(month: String) -> [String: Any] {
        ["subscription": ["sections": [[
            "id": 1, "jwId": 42, "code": "MATH.01", "kind": "regular",
            "semester": ["id": 7, "code": "term", "nameCn": "Term",
                         "startDate": "2026-\(month)-01T00:00:00+08:00", "endDate": "2026-\(month)-28T00:00:00+08:00"],
        ]]]]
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
