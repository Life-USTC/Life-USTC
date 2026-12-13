import XCTest
@testable import Life_USTC

final class ServerScheduleTests: XCTestCase {
    func testDateLabelsUseTheCampusDayForDateOnlyAndOffsetTimestamps() {
        for value in [
            "2026-12-14", "2026-12-14T00:00:00+08:00", "2026-12-13T16:00:00Z",
            "2026-12-13T16:00:00.123Z", "2026-12-13T08:00:00-08:00",
        ] {
            XCTAssertEqual(ProductCalendar.dayLabel(for: value), "2026-12-14", value)
        }
        XCTAssertEqual(ProductCalendar.dayLabel(for: "2026-12-13T15:59:59.999Z"), "2026-12-13")
        for raw in ["", "2026-02-29", "2026-02-29T08:00:00Z", "2026-12-14T00:00:00Zother"] {
            XCTAssertNil(ProductCalendar.dayLabel(for: raw), raw)
        }
        XCTAssertNil(ProductCalendar.dayLabel(for: nil))
    }

    func testLocationUsesTheFirstNonblankLabelAndNeverDisplaysAnInternalID() throws {
        var item = meeting
        var room: [String: Any] = ["id": 4570, "namePrimary": "  Room 206 ", "name": "  ", "code": "GH-206",
                                  "building": ["id": 35, "namePrimary": " ", "code": "GH"]]
        item["room"] = room
        item["customPlace"] = " Library "
        XCTAssertEqual(try decode(item).location, "Library")
        item["customPlace"] = " \n"
        let scheduled = try decode(item)
        XCTAssertEqual(scheduled.location, "Room 206")
        XCTAssertEqual(scheduled.room?.building?.displayName, "GH")
        room["namePrimary"] = NSNull()
        item["room"] = room
        XCTAssertEqual(try decode(item).location, "GH-206")
        item["room"] = NSNull()
        XCTAssertNil(try decode(item).location)
        XCTAssertNil(try decode(meeting).location)
    }

    func testMalformedMeetingClocksStayUnknownAndMidnightRemainsValid() throws {
        var item = meeting
        item["startTime"] = 0
        let clock = try decode(item).clock
        XCTAssertEqual(clock.start, 0)
        XCTAssertEqual(clock.end, 1210)
        item["startTime"] = "8：09"
        XCTAssertEqual(try decode(item).clock.start, 809)
        for invalid in ["", "invalid", "08:", "8:7", "24:10", "08:60", "08::00", "9:-2", -1, 2400] as [Any] {
            item["startTime"] = invalid
            let clock = try decode(item).clock
            XCTAssertNil(clock.start, "\(invalid)")
            XCTAssertFalse(clock.displayText.contains("00:00"))
        }
    }

    private var meeting: [String: Any] {
        [
            "id": 3, "weekday": 1, "date": "2026-12-13T16:00:00Z",
            "startTime": "09:45", "endTime": "12:10", "roomId": 4570,
        ]
    }

    private func decode(_ item: [String: Any]) throws -> ServerScheduleEntry {
        try JSONDecoder().decode(ServerScheduleEntry.self, from: JSONSerialization.data(withJSONObject: item))
    }
}
