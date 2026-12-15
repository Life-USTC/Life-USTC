import XCTest
@testable import Life_USTC

final class BusDepartureTests: XCTestCase {
    func testFridayAfterLastTripUsesSundayServiceDateInBothLocales() throws {
        var sunday = trip(7130, departure: "06:50", arrival: "07:00")
        sunday["serviceDate"] = "2026-12-13"
        sunday["dayType"] = "sunday"
        sunday["departureAtMs"] = 1_797_115_800_000
        sunday["arrivalAtMs"] = 1_797_116_400_000
        let response = try decode(["timeZone": "Asia/Shanghai", "departures": [trip(72, status: "departed")],
                                   "nextDeparture": sunday, "nextAvailableDeparture": sunday])
        let options = response.boardingOptions
        XCTAssertEqual(options.map(\.id), [7130])
        let first = try XCTUnwrap(options.first)
        XCTAssertEqual(response.timeZone, ProductCalendar.timeZone.identifier)
        let english = try XCTUnwrap(first.serviceDayTitle(locale: Locale(identifier: "en_US")))
        let chinese = try XCTUnwrap(first.serviceDayTitle(locale: Locale(identifier: "zh_Hans_CN")))
        XCTAssertTrue(english.contains("Sun") && english.contains("Dec") && english.contains("13") && english.contains("2026"), english)
        XCTAssertTrue(chinese.filter { !$0.isWhitespace }.contains("2026年12月13日"), chinese)
        XCTAssertFalse(first.arrivesNextDay)
    }

    func testCanonicalDepartureWinsAndThreeOptionsExcludeDuplicatesAndDepartedTrips() throws {
        var canonical = trip(4)
        canonical["departureEstimated"] = true
        let options = try decode([
            "nextDeparture": canonical,
            "departures": [trip(1, status: "departed"), trip(4), trip(5), trip(5), trip(6), trip(7)],
        ]).boardingOptions
        XCTAssertEqual(options.map(\.id), [4, 5, 6])
        XCTAssertEqual(options.first?.departureClock, "~23:40")
    }

    func testExplicitNoServiceCannotPromoteLegacyOrUnknownTrips() throws {
        let response = try decode(["nextDeparture": NSNull(), "nextAvailableDeparture": trip(2),
                                   "departures": [trip(1)], "message": "No matching route."])
        XCTAssertTrue(response.boardingOptions.isEmpty)
        XCTAssertEqual(response.message, "No matching route.")
        var unknown = trip(3)
        unknown["departureTime"] = NSNull()
        XCTAssertTrue(try decode(["nextDeparture": unknown]).boardingOptions.isEmpty)
        XCTAssertTrue(try decode(["nextDeparture": trip(4, status: "departed")]).boardingOptions.isEmpty)
    }

    func testLegacyResponsePrefersUpcomingThenFallbackWithoutInventingADate() throws {
        let next = try decode(["departures": [trip(1, status: "departed"), trip(2)], "nextAvailableDeparture": trip(3)])
        XCTAssertEqual(next.boardingOptions.map(\.id), [2])
        let fallback = try decode(["nextAvailableDeparture": trip(3)])
        let service = try XCTUnwrap(fallback.boardingOptions.first)
        XCTAssertEqual(service.id, 3)
        XCTAssertNil(service.serviceDayTitle(locale: .current))
        XCTAssertEqual(service.arrivalClock, "00:20")
    }

    func testShanghaiMidnightCanFallWithinOneUTCDay() throws {
        var late = trip(1)
        late["serviceDate"] = "2026-12-11"
        late["departureAtMs"] = 1_797_003_600_000
        late["arrivalAtMs"] = 1_797_006_000_000
        late["arrivalEstimated"] = true
        let service = try XCTUnwrap(decode(["nextDeparture": late]).nextDeparture)
        XCTAssertTrue(service.arrivesNextDay)
        XCTAssertEqual(service.arrivalClock, String(format: "%@ next day".localized, "~00:20"))
    }

    func testUTCMidnightEqualAndUnknownTimesDoNotImplyNextDay() throws {
        var morning = trip(1, departure: "06:50", arrival: "08:15")
        morning["departureAtMs"] = 1_797_115_800_000
        morning["arrivalAtMs"] = 1_797_120_900_000
        XCTAssertFalse(try XCTUnwrap(decode(["nextDeparture": morning]).nextDeparture).arrivesNextDay)
        morning["arrivalAtMs"] = morning["departureAtMs"]
        XCTAssertFalse(try XCTUnwrap(decode(["nextDeparture": morning]).nextDeparture).arrivesNextDay)
        morning["arrivalAtMs"] = NSNull()
        morning["arrivalTime"] = NSNull()
        let unknown = try XCTUnwrap(decode(["nextDeparture": morning]).nextDeparture)
        XCTAssertFalse(unknown.arrivesNextDay)
        XCTAssertEqual(unknown.arrivalClock, "Unknown time".localized)
    }

    func testInvalidDatesAndManualDayPreviewsNeverClaimAnActualDate() throws {
        for date in ["2026-02-30", "2026-12-11T23:40", "2026-12-13", ""] {
            var weekday = trip(1)
            weekday["serviceDate"] = date
            let service = try XCTUnwrap(decode(["nextDeparture": weekday]).nextDeparture)
            XCTAssertNil(service.serviceDayTitle(locale: .current), date)
        }
    }

    private func decode(_ fields: [String: Any]) throws -> ServerBusNextResponse {
        var json: [String: Any] = ["atTime": "2026-12-11T23:30:00+08:00", "dayType": "weekday",
                                   "totalRoutes": 1, "departures": []]
        json.merge(fields) { _, new in new }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ServerBusNextResponse.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func trip(_ id: Int, departure: String = "23:40", arrival: String = "00:20",
                      status: String = "upcoming") -> [String: Any] {
        ["tripId": id, "routeId": 7, "route": ["id": 7, "nameCn": "校车", "descriptionPrimary": "Direct"],
         "departureTime": departure, "arrivalTime": arrival, "departureEstimated": false, "arrivalEstimated": false,
         "dayType": "weekday", "status": status]
    }
}
