import XCTest
@testable import Life_USTC

final class BusCalendarTests: XCTestCase {
    private var client: ServerClient!

    override func setUp() {
        MockURLProtocol.reset()
        client = ServerClient(configuration: .init(baseURL: URL(string: "https://bus.example")!,
                                                  session: MockURLProtocol.mockSession(), tokenStore: MockTokenStore()))
    }

    override func tearDown() {
        MockURLProtocol.reset()
        client = nil
    }

    func testCalendarOperationsResolveThroughCoreAndKeepVersionAndClock() throws {
        let timetable = try ServerEndpoint.busCalendar(serviceDate: "2026-12-21", versionKey: "term")
            .buildURLRequest(baseURL: client.baseURL)
        XCTAssertEqual(timetable.url?.path, "/api/catalog/bus/calendar")
        XCTAssertEqual(query(timetable), ["serviceDate": "2026-12-21", "versionKey": "term"])
        let preview = try ServerEndpoint.busCalendar(serviceDate: nil, versionKey: nil).buildURLRequest(baseURL: client.baseURL)
        XCTAssertTrue(query(preview).isEmpty)
        let next = try ServerEndpoint.busCalendarNext(.init(
            originCampusId: 9, destinationCampusId: 1, versionKey: "term",
            atTime: "2026-12-21T00:00:00+08:00", locale: "zh-cn"
        )).buildURLRequest(baseURL: client.baseURL)
        XCTAssertEqual(next.url?.path, "/api/catalog/bus/calendar/next")
        XCTAssertEqual(query(next)["originCampusId"], "9")
        XCTAssertEqual(query(next)["versionKey"], "term")
        XCTAssertEqual(query(next)["atTime"], "2026-12-21T00:00:00+08:00")
        XCTAssertNil(next.value(forHTTPHeaderField: "Authorization"))
    }

    func testShanghaiRolloverAndFullDaySelection() throws {
        let now = try XCTUnwrap(ProductCalendar.date(from: "2026-12-20T16:01:00Z"))
        let yesterday = try XCTUnwrap(ProductCalendar.date(from: "2026-12-20T15:59:00Z"))
        XCTAssertEqual(ServerBusCalendar.day(now), "2026-12-21")
        XCTAssertNil(ServerBusCalendar.startTime(for: now, now: now))
        XCTAssertNil(ServerBusCalendar.startTime(for: nil, now: now))
        XCTAssertEqual(ServerBusCalendar.startTime(for: yesterday, now: now), "2026-12-20T00:00:00+08:00")
        XCTAssertEqual(ServerBusCalendar.startTime(for: now, now: yesterday), "2026-12-21T00:00:00+08:00")
    }

    func testHolidayUsesActualCivilDayAndFiltersBoardingClockOnlyToday() throws {
        let date = try XCTUnwrap(ProductCalendar.date(from: "2026-10-01T09:00:00+08:00"))
        let day = ServerBusCalendar(timetable: try decode(timetable()), date: date)
        XCTAssertFalse(day.isPreview)
        XCTAssertEqual(day.dayType, .weekday)
        XCTAssertEqual(day.timetable.service?.kind, "holiday")
        let routes = day.routes(from: 1, to: 2)
        XCTAssertEqual(routes.map(\.id), [10])
        XCTAssertTrue(day.routes(from: 2, to: 1).isEmpty)
        XCTAssertEqual(day.tables(for: routes).first?.pattern, "sunday")
        XCTAssertEqual(day.mapTimetable.routes.map(\.id), [10])
        XCTAssertEqual(day.mapTimetable.campuses.map(\.id), [1, 2])
        XCTAssertTrue(day.trips(on: 10, boardingAt: 1, showDeparted: false, now: date).isEmpty)
        let earlier = ProductCalendar.addingDays(-1, to: date)
        let trip = try XCTUnwrap(day.trips(on: 10, boardingAt: 1, showDeparted: false, now: earlier).first)
        XCTAssertEqual(trip.serviceInfo?.via, "科花西苑北门")
        XCTAssertTrue(trip.serviceInfo?.extra == true)
        XCTAssertEqual(ServerBusStopClock.at(campusID: 2, trip: trip), .init(minutes: 500, estimated: true))
        XCTAssertEqual(day.trips(on: 10, boardingAt: 1, showDeparted: true, now: date).count, 1)
        XCTAssertEqual(day.timetable.service?.isSuspended(routes: routes), false)
        XCTAssertEqual(day.timetable.service?.isSuspended(routes: day.routes(from: 1, to: 8)), true)
    }

    func testUnpublishedServiceNeverReusesRecurringTripsOrMarkers() throws {
        var body = timetable()
        body["service"] = ["date": "2027-01-18", "dayType": "weekday", "status": "unpublished", "tables": []] as [String: Any]
        let calendar = ServerBusCalendar(timetable: try decode(body), date: try XCTUnwrap(ProductCalendar.date(from: "2027-01-18")))
        XCTAssertFalse(calendar.isPreview)
        XCTAssertTrue(calendar.runningTrips.isEmpty)
        XCTAssertTrue(calendar.mapTimetable.routes.isEmpty)
        XCTAssertTrue(calendar.mapTimetable.campuses.isEmpty)
        XCTAssertEqual(calendar.timetable.service?.isSuspended(routes: calendar.timetable.routes), false)
    }

    func testWrongDayIsRejectedAndOnlyMissingEndpointCanFallBack() async throws {
        MockURLProtocol.requestHandler = { request in
            try self.response(request, self.timetable())
        }
        do {
            _ = try await client.fetchBusService(date: "2026-12-21", versionKey: nil)
            XCTFail("Accepted a response for the wrong service date")
        } catch ServerError.decodingError { }
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 1)

        MockURLProtocol.reset()
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/bus/calendar" {
                return try self.response(request, ["error": "Missing endpoint"], status: 404)
            }
            var legacy = self.timetable()
            legacy.removeValue(forKey: "service")
            return try self.response(request, legacy)
        }
        let legacy = try await client.fetchBusService(date: "2026-12-21", versionKey: "old")
        XCTAssertNil(legacy.service)
        XCTAssertEqual(MockURLProtocol.capturedRequests.map { $0.url?.path }, ["/api/catalog/bus/calendar", "/api/catalog/bus"])
        XCTAssertEqual(query(try XCTUnwrap(MockURLProtocol.capturedRequests.last))["versionKey"], "old")
    }

    func testNextResponseKeepsCrossDateServiceAndUnknownArrival() throws {
        let next: [String: Any] = [
            "atTime": "2026-12-20T23:00:00+08:00", "dayType": "sunday", "totalRoutes": 1, "departures": [],
            "service": ["date": "2026-12-20", "dayType": "sunday", "status": "suspended", "tables": []] as [String: Any],
            "nextService": ["date": "2026-12-21", "dayType": "weekday", "status": "scheduled", "season": "term", "tables": []] as [String: Any],
            "nextDeparture": [
                "tripId": 7, "routeId": 5, "serviceDate": "2026-12-21", "dayType": "weekday", "status": "upcoming",
                "departureTime": "07:20", "departureEstimated": false, "arrivalEstimated": false,
                "route": ["id": 5, "nameCn": "南门", "descriptionPrimary": "南门 → 东区"] as [String: Any],
                "serviceInfo": ["title": "高新校区", "sourceUrl": "https://www.ustc.edu.cn/", "extra": false,
                                "added": true, "boarding": "体育馆"] as [String: Any]
            ] as [String: Any]
        ]
        let value = try client.decoder.decode(ServerBusNextResponse.self, from: JSONSerialization.data(withJSONObject: next))
        XCTAssertEqual(value.service?.status, "suspended")
        XCTAssertEqual(value.nextService?.date, "2026-12-21")
        let first = try XCTUnwrap(value.boardingOptions.first)
        XCTAssertEqual(first.serviceInfo?.boarding, "体育馆")
        XCTAssertEqual(first.serviceInfo?.added, true)
        XCTAssertNil(first.arrivalTime)
    }

    private func timetable() -> [String: Any] {
        let campuses = [1, 2, 8].map { id -> [String: Any] in
            ["id": id, "nameCn": "Campus \(id)", "latitude": 31.8, "longitude": 117.2]
        }
        let routes = [1, 2].map { index -> [String: Any] in
            ["id": 9 + index, "stops": [["stopOrder": 0, "campus": campuses[0]],
                                         ["stopOrder": 1, "campus": campuses[index]]]]
        }
        let trip: [String: Any] = [
            "id": 9, "routeId": 10, "position": 0, "dayType": "weekday",
            "stopTimes": [["stopOrder": 0, "campusId": 1, "minutesSinceMidnight": 480],
                          ["stopOrder": 1, "campusId": 2, "minutesSinceMidnight": 500, "estimated": true]] as [[String: Any]],
            "serviceInfo": ["title": "加班车", "extra": true, "added": false, "sourceUrl": "https://www.ustc.edu.cn/",
                            "via": "科花西苑北门"] as [String: Any]
        ]
        let tables = ["sunday", "off"].enumerated().map { index, pattern -> [String: Any] in
            ["title": "Line \(index)", "url": "https://www.ustc.edu.cn/", "extra": false,
             "pattern": pattern, "routeIds": [10 + index], "from": "2026-09-01", "until": "2027-01-15"]
        }
        return [
            "locale": "zh-cn", "fetchedAt": "2026-10-01T09:00:00+08:00", "availableVersions": [],
            "campuses": campuses, "routes": routes, "trips": [trip],
            "service": ["date": "2026-10-01", "dayType": "weekday", "status": "scheduled",
                        "kind": "holiday", "season": "term", "tables": tables] as [String: Any]
        ]
    }

    private func decode(_ body: [String: Any]) throws -> ServerCampusBusTimetable {
        try client.decoder.decode(ServerCampusBusTimetable.self, from: JSONSerialization.data(withJSONObject: body))
    }

    private func query(_ request: URLRequest) -> [String: String] {
        let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    private func response(_ request: URLRequest, _ object: [String: Any], status: Int = 200) throws -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
         try JSONSerialization.data(withJSONObject: object))
    }
}
