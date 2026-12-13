import XCTest
@testable import Life_USTC

final class ServerBusContractTests: XCTestCase {
    func testCompleteTimetablePreservesDayTypesStopColumnsAndRouteOrder() throws {
        let campuses: [[String: Any]] = [
            ["id": 1, "nameCn": "东区", "nameEn": "East", "latitude": 31.84, "longitude": 117.26],
            ["id": 2, "nameCn": "中区", "latitude": 31.83, "longitude": 117.25],
            ["id": 3, "nameCn": "西区", "latitude": 31.82, "longitude": 117.24],
        ]
        let stops: [[String: Any]] = [
            ["stopOrder": 2, "campus": campuses[2]],
            ["stopOrder": 0, "campus": campuses[0]],
            ["stopOrder": 1, "campus": campuses[1]],
        ]
        func trip(_ id: Int, _ day: String, _ position: Int, _ time: String) -> [String: Any] {
            [
                "id": id, "routeId": 7, "dayType": day, "position": position,
                "stopTimes": [
                    ["stopOrder": 2, "time": "19:20"],
                    ["stopOrder": 0, "time": time],
                    ["stopOrder": 1, "time": NSNull(), "isPassThrough": true],
                ],
            ]
        }
        let json: [String: Any] = [
            "campuses": campuses,
            "routes": [["id": 7, "stops": stops], ["id": 2, "stops": stops]],
            "trips": [trip(1, "weekday", 2, "19:00"), trip(2, "saturday", 1, "10:00"), trip(3, "sunday", 1, "11:00"), trip(4, "weekday", 1, "08:00")],
            "notice": ["message": "按公布时刻发车", "url": "https://example.com/timetable"],
        ]
        let response = try JSONDecoder().decode(ServerBusResponse.self, from: JSONSerialization.data(withJSONObject: json))
        let data = USTCBusData(serverResponse: response)

        XCTAssertEqual(data.routes.map(\.id), [7, 2])
        XCTAssertEqual(data.routes.first?.campuses.map(\.id), [1, 2, 3])
        XCTAssertEqual(data.campuses.first?.latitude, 31.84)
        XCTAssertEqual(data.schedules(for: .weekday).first?.time, [["08:00", nil, "19:20"], ["19:00", nil, "19:20"]])
        XCTAssertEqual(data.schedules(for: .saturday).first?.time.first?.first, "10:00")
        XCTAssertEqual(data.schedules(for: .sunday).first?.time.first?.first, "11:00")
        XCTAssertEqual(data.schedules(for: .sunday).last?.id, 2)
        XCTAssertEqual(data.schedules(for: .sunday).last?.time.count, 0)
        XCTAssertEqual(data.message?.message, "按公布时刻发车")
        let english = USTCBusData(serverResponse: response, locale: Locale(identifier: "en-US"))
        XCTAssertEqual(english.routes.first?.campuses.map(\.name), ["East", "中区", "西区"])
    }

    func testExistingStaticWeekendPayloadStillSupportsBothDays() throws {
        let json = """
        {"campuses":[],"routes":[],"weekday_routes":[],"weekend_routes":[{"id":1,"route":{"id":1,"campuses":[]},"time":[["10:00"]]}]}
        """
        let data = try JSONDecoder().decode(USTCBusData.self, from: Data(json.utf8))
        XCTAssertEqual(data.schedules(for: .saturday).first?.time, [["10:00"]])
        XCTAssertEqual(data.schedules(for: .sunday).first?.time, [["10:00"]])
    }

    func testMissingTimetableCannotSilentlyDecodeAsEmptySuccess() {
        XCTAssertThrowsError(try JSONDecoder().decode(ServerBusResponse.self, from: Data("{}".utf8)))
    }

    private func publication(_ days: [String: [String]]) throws -> USTCBusData {
        let campuses: [[String: Any]] = ["East", "West", "Gaoxin"].enumerated().map {
            ["id": $0.offset, "name": $0.element, "latitude": 31.84, "longitude": 117.26]
        }
        let route: [String: Any] = ["id": 8, "campuses": campuses]
        var document: [String: Any] = ["campuses": campuses, "routes": [route], "weekday_routes": []]
        for (day, departures) in days {
            let rows: [[Any]] = departures.map { [$0, NSNull(), "19:30"] }
            let schedule: [String: Any] = ["id": 10, "route": route, "time": rows]
            document[day + "_routes"] = departures.isEmpty ? [] : [schedule]
        }
        let data = try JSONSerialization.data(withJSONObject: document)
        return try JSONDecoder().decode(USTCBusData.self, from: data)
    }

    func testPublicTimetableKeepsSplitWeekendsAndPassThroughStops() throws {
        let table = try publication(["weekday": ["07:30"], "saturday": ["13:20"], "sunday": ["19:05"]])
        XCTAssertEqual(table.schedules(for: .weekday).first?.time, [["07:30", nil, "19:30"]])
        XCTAssertEqual(table.schedules(for: .saturday).first?.time, [["13:20", nil, "19:30"]])
        XCTAssertEqual(table.schedules(for: .sunday).first?.time, [["19:05", nil, "19:30"]])
        XCTAssertEqual(table.schedules(for: .saturday).first?.route.id, 8)
    }

    func testPublicTimetableDistinguishesEmptyServiceFromMissingWeekendData() throws {
        let mixed = try publication(["weekend": ["10:00"], "sunday": []])
        XCTAssertEqual(mixed.schedules(for: .saturday).count, 1)
        XCTAssertTrue(mixed.schedules(for: .sunday).isEmpty)
        XCTAssertThrowsError(try publication([:]))
        XCTAssertThrowsError(try publication(["saturday": []]))
        XCTAssertThrowsError(try publication(["sunday": []]))
    }

    func testPublicDeparturesUseCampusMinuteOnlyOnTheActiveDay() throws {
        let table = try publication(["weekend": ["07:30", "08:00", "12:00"]])
        let route = try XCTUnwrap(table.schedules(for: .saturday).first)
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-12T00:00:59Z"))
        let now = route.departures(on: .saturday, at: date, showDeparted: false)
        XCTAssertEqual(now.rows, [1, 2])
        XCTAssertEqual(now.next, 1)
        XCTAssertTrue(now.hidden)
        let following = route.departures(on: .saturday, at: date.addingTimeInterval(1), showDeparted: true)
        XCTAssertEqual(following.rows, [0, 1, 2])
        XCTAssertEqual(following.next, 2)
        let browsing = route.departures(on: .sunday, at: date, showDeparted: false)
        XCTAssertEqual(browsing.rows, [0, 1, 2])
        XCTAssertNil(browsing.next)
        XCTAssertFalse(browsing.hidden)
    }

    func testPublicDeparturesSkipShortRowsAndNeverPromoteInvalidTimes() throws {
        let table = try publication(["weekend": ["09:15", "08:20"]])
        let source = try XCTUnwrap(table.schedules(for: .saturday).first)
        let route = USTCRouteSchedule(
            id: source.id, route: source.route,
            time: source.time + [[], ["08:00"], [nil, nil, "08:15"], ["08:60", nil, "09:15"]]
        )
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-12T00:00:00Z"))
        let trips = route.departures(on: .saturday, at: date, showDeparted: false)
        XCTAssertEqual(trips.rows, [0, 1, 4, 5])
        XCTAssertEqual(trips.next, 1)
    }

    @MainActor
    func testPublicTimetableUsesTheSignedOutSourceAndPrefersTheAuthenticatedServer() async throws {
        let published = try publication(["weekend": ["07:30"]])
        let current = try publication(["weekend": ["10:00"]])
        var calls: [String] = []
        for signedIn in [false, true] {
            let model = USTCBusTimetable()
            await model.load(authenticated: signedIn, server: {
                calls.append("server")
                return current
            }, fallback: {
                calls.append("static")
                return published
            })
            XCTAssertEqual(model.data, signedIn ? current : published)
            XCTAssertFalse(model.failed)
        }
        XCTAssertEqual(calls, ["static", "server"])
    }

    @MainActor
    func testPublicTimetableReportsFailureAndRetriesTheSameSourceOrder() async throws {
        let model = USTCBusTimetable()
        let published = try publication(["weekend": ["07:30"]])
        var calls: [String] = []
        for retry in [false, true] {
            await model.load(authenticated: true, server: {
                calls.append("server")
                throw URLError(.notConnectedToInternet)
            }, fallback: {
                calls.append("static")
                guard retry else { throw URLError(.badServerResponse) }
                return published
            })
            XCTAssertEqual(model.failed, !retry)
            XCTAssertEqual(model.data, retry ? published : nil)
        }
        XCTAssertEqual(calls, ["server", "static", "server", "static"])
    }

    @MainActor
    func testLateStaticSuccessAndFailureKeepTheNewerTimetable() async throws {
        let old = try publication(["weekend": ["07:30"]])
        let current = try publication(["weekend": ["17:30"]])
        for fails in [false, true] {
            let model = USTCBusTimetable()
            await model.load(authenticated: false, fallback: {
                await model.load(authenticated: true, server: { current })
                if fails { throw URLError(.timedOut) }
                return old
            })
            XCTAssertEqual(model.data, current)
            XCTAssertFalse(model.failed)
        }
    }

    @MainActor
    func testCancelledAndSupersededReadsCannotStartFallbackOrReplaceTheTimetable() async throws {
        let model = USTCBusTimetable()
        let published = try publication(["weekend": ["07:30"]])
        let cancelled = Task { @MainActor in
            await model.load(authenticated: true, server: {
                withUnsafeCurrentTask { $0?.cancel() }
                throw URLError(.cancelled)
            }, fallback: {
                XCTFail("A cancelled request started a fallback")
                return published
            })
        }
        await cancelled.value
        XCTAssertNil(model.data)
        XCTAssertFalse(model.failed)
        await model.load(authenticated: true, server: {
            await model.load(authenticated: false, fallback: { published })
            throw URLError(.timedOut)
        }, fallback: {
            XCTFail("An older server failure started a fallback")
            throw URLError(.badServerResponse)
        })
        XCTAssertEqual(model.data, published)
        XCTAssertFalse(model.failed)
    }
}
