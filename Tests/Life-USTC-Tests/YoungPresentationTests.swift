import XCTest
@testable import Life_USTC

final class YoungPresentationTests: XCTestCase {
    func testOrganizerDigestLocalizesOnlyItsPrefixAndPreservesActivityNames() {
        let multiple = notification(kind: "organizer_digest", body: "2 个新活动 / new events: Quantum Lab, 中文活动")
        XCTAssertEqual(YoungFormatting.notificationDescription(multiple),
                       String(format: "%d new activities: ".localized, 2) + "Quantum Lab, 中文活动")
        let single = notification(kind: "organizer_digest", body: "1 个新活动 / new events: Quantum Lab")
        XCTAssertEqual(YoungFormatting.notificationDescription(single),
                       String(format: "%d new activity: ".localized, 1) + "Quantum Lab")
        let unchanged = notification(kind: "organizer_digest", body: "A future digest format")
        XCTAssertEqual(YoungFormatting.notificationDescription(unchanged), "A future digest format")
        let organizers = "中国科学技术大学 · 学生吉他协会"
        let exactActivity = notification(kind: "organizer_digest", body: organizers, youngId: "new-event")
        XCTAssertEqual(YoungFormatting.notificationDescription(exactActivity),
                       String(format: "New activity from %@".localized, organizers))
    }

    func testSourceUnavailableReminderStaysDistinctFromAnOrdinaryActivityChange() {
        let unavailable = notification(kind: "event_changed", body: "来源暂缺，请核实校方信息 / Source unavailable; check the official event page.")
        XCTAssertEqual(YoungFormatting.notificationDescription(unavailable),
                       "The source is currently unavailable. Check the official event page before attending or registering.".localized)
        let changed = notification(kind: "event_changed", body: "Activity updated")
        XCTAssertEqual(YoungFormatting.notificationDescription(changed),
                       "Activity details or source availability changed. Check the latest time, venue and registration status.".localized)
    }

    func testReminderTimingMatchesServerLeadTimes() {
        XCTAssertEqual(YoungFormatting.notificationDescription(notification(kind: "signup_deadline", body: "")),
                       "Registration closes within 24 hours. Check the deadline before signing up.".localized)
        XCTAssertEqual(YoungFormatting.notificationDescription(notification(kind: "event_start", body: "")),
                       "This activity starts within an hour. Check the time and venue.".localized)
    }

    func testActivityChangeExplainsItsSpecificChangesInTheAppLanguage() {
        let chinese = "地点：东区 2201 → 东区 2203"
        let english = "Venue: East Campus 2201 → East Campus 2203"
        let revised = notification(kind: "event_changed", body: chinese + "\n\n" + english)
        XCTAssertEqual(YoungFormatting.notificationDescription(revised, locale: Locale(identifier: "zh-Hans")), chinese)
        XCTAssertEqual(YoungFormatting.notificationDescription(revised, locale: Locale(identifier: "en-US")), english)
    }

    func testUpstreamStatusTakesPrecedenceOverActiveFlag() throws {
        let active = try event("active", status: "  Registration starts soon  ")
        let paused = try event("closed", status: "Source registration paused", active: false)
        XCTAssertEqual(status(active).publication, "Registration starts soon")
        XCTAssertEqual(status(paused).publication, "Source registration paused")
        XCTAssertTrue(status(paused).summary.contains("Source registration paused"))
    }

    func testBlankStatusAndMissingDatesNeverInferRegistrationFromMembership() throws {
        for active in [true, false] {
            let activity = try event("unknown", start: nil, end: nil, status: " \n ", active: active)
            XCTAssertNil(status(activity).activity)
            XCTAssertNil(status(activity).registration)
            XCTAssertEqual(status(activity).summary,
                           (active ? "In source signup list" : "Not in source signup list").localized)
        }
        let noDates = try event("coded", status: "报名中", signupCode: "26", requiresSignup: true)
        XCTAssertEqual(status(noDates).registration, .unconfirmed)
        XCTAssertNil(status(noDates).publication)
        XCTAssertEqual(noDates.officialWebsiteURL?.absoluteString, "https://young.ustc.edu.cn")
    }

    func testRegistrationUsesConfirmedWindowAndStopsAtTheFirstEndingBoundary() throws {
        let event = try event("activity", signupCode: "26", requiresSignup: true, opens: 10, closes: 55)
        XCTAssertEqual(status(event, at: 9).registration, .upcoming)
        XCTAssertEqual(status(event, at: 10).registration, .open)
        XCTAssertEqual(status(event, at: 54).registration, .open)
        XCTAssertEqual(status(event, at: 55).registration, .closed)
        XCTAssertEqual(status(event, at: 55).activity, .upcoming)
        XCTAssertEqual(status(event, at: 60).activity, .ongoing)
        XCTAssertEqual(status(event, at: 120).activity, .ended)
        let late = try self.event("late", signupCode: "26", requiresSignup: true, opens: 10, closes: 180)
        XCTAssertEqual(status(late, at: 120).registration, .closed)
        XCTAssertEqual(YoungEventStatus.transitions(for: event, now: instant(15)), [15, 55, 60, 120].map(instant))
    }

    func testClosedSignupAndPublicationAreSeparateFromAnOngoingActivity() throws {
        let explicit = try event("club", status: "报名已结束", active: false, requiresSignup: true)
        XCTAssertEqual(status(explicit).activity, .ongoing)
        XCTAssertEqual(status(explicit).registration, .closed)
        let publication = try event("hours", status: "学时公示中", signupCode: "28")
        XCTAssertEqual(status(publication).publication, "学时公示中")
        XCTAssertEqual(status(publication).registration, .closed)
        XCTAssertTrue(status(publication).summary.contains("学时公示中"))
        let stale = try event("stale", status: " 报名已结束 ", signupCode: "26", requiresSignup: true,
                              opens: 30, closes: 100)
        XCTAssertEqual(status(stale).registration, .closed)
    }

    func testOnlyConfirmedSignupFactsPermitAnOpenLabel() throws {
        let inactive = try event("unlisted", active: false, signupCode: "26", requiresSignup: true, opens: 10, closes: 120)
        let optional = try event("optional", signupCode: "26", requiresSignup: false, opens: 10, closes: 120)
        let missing = try event("missing", signupCode: "26", requiresSignup: true, opens: 10, closes: 120, missing: true)
        let unknown = try event("unknown", signupCode: "26", opens: 10, closes: 120)
        let wrongCode = try event("not-signup", activityCode: "26", requiresSignup: true, opens: 10, closes: 120)
        let noStart = try event("no-start", signupCode: "26", requiresSignup: true, closes: 120)
        let noEnd = try event("no-end", signupCode: "26", requiresSignup: true, opens: 10)
        XCTAssertEqual(status(optional).registration, .notRequired)
        XCTAssertEqual(status(missing).registration, .missing)
        for activity in [inactive, unknown, wrongCode, noStart, noEnd] {
            XCTAssertEqual(status(activity).registration, .unconfirmed, activity.youngId)
        }
        XCTAssertNil(status(try event("reversed", start: 120, end: 60)).activity)
        XCTAssertNil(status(try event("start-only", end: nil)).activity)
    }

    func testModuleNamesUseFullLabelsWithoutChangingOriginalQueryValues() {
        XCTAssertEqual(YoungModule.choices.map(\.id), ["德", "智", "体", "美", "劳"])
        XCTAssertEqual(YoungModule.choices.map(\.code), ["d", "z", "t", "m", "l"])
        XCTAssertEqual(YoungModule.choices.map(\.title), ["德育", "智育", "体育", "美育", "劳育"])
        for module in YoungModule.choices {
            XCTAssertEqual(YoungModule.title(module.id, code: nil), module.title)
            XCTAssertEqual(YoungModule.title(module.title, code: nil), module.title)
            XCTAssertEqual(YoungModule.title(nil, code: module.code), module.title)
            XCTAssertEqual(YoungModule.title(module.code, code: nil), module.title)
        }
        XCTAssertEqual(YoungModule.title("美", code: "d"), "德育")
        XCTAssertEqual(YoungModule.title("未来模块", code: " z "), "智育")
        XCTAssertEqual(YoungModule.title("未来模块", code: "future"), "未来模块")
        XCTAssertEqual(YoungModule.title("美", code: "future"), "美")
        XCTAssertEqual(YoungModule.title(nil, code: "future"), "future")
        XCTAssertEqual(YoungModule.title(" 美 ", code: " "), "美育")
        XCTAssertNil(YoungModule.title(" ", code: nil))
    }

    func testActivityRangeFollowsTheReadersLocaleAndShanghaiDay() {
        let start = instant(16 * 60 + 30)
        let end = instant(17 * 60)
        let english = YoungFormatting.dateRange(start, end, locale: Locale(identifier: "en_US"))
        let chinese = YoungFormatting.dateRange(start, end, locale: Locale(identifier: "zh_CN"))
        XCTAssertTrue(english.contains("Jan 2"), english)
        XCTAssertTrue(chinese.contains("1月2日"), chinese)
        XCTAssertEqual(english.components(separatedBy: "Jan 2").count, 2)
        XCTAssertTrue(chinese.contains("0:30"), chinese)
        XCTAssertTrue(chinese.contains("1:00"), chinese)
        let heading = YoungFormatting.dayTitle(start, locale: Locale(identifier: "en_US"))
        XCTAssertTrue(heading.contains("Friday") && heading.contains("Jan 2"), heading)
        let overnight = YoungFormatting.dateRange(instant(15 * 60), end, locale: Locale(identifier: "en_US"))
        XCTAssertTrue(overnight.contains("Jan 1") && overnight.contains("Jan 2"), overnight)
    }

    func testActivityDatesKeepTheShanghaiYearForCompleteAndPartialRanges() {
        let beforeNewYear = instant(-8 * 60 - 15)
        let afterNewYear = instant(-8 * 60 + 15)
        for (language, first, last) in [("en_US", "Dec 31", "Jan 1"), ("zh_CN", "12月31日", "1月1日")] {
            let locale = Locale(identifier: language)
            let overnight = YoungFormatting.dateRange(beforeNewYear, afterNewYear, locale: locale)
            XCTAssertTrue(overnight.contains(first) && overnight.contains("1969"), overnight)
            XCTAssertTrue(overnight.contains(last) && overnight.contains("1970"), overnight)
            let sameDay = YoungFormatting.dateRange(afterNewYear, instant(0), locale: locale)
            XCTAssertEqual(sameDay.components(separatedBy: "1970").count, 2, sameDay)
            let startOnly = YoungFormatting.dateRange(beforeNewYear, nil, locale: locale)
            XCTAssertTrue(startOnly.contains("1969") && !startOnly.contains("1970"), startOnly)
            let endOnly = YoungFormatting.dateRange(nil, afterNewYear, locale: locale)
            XCTAssertTrue(endOnly.contains("1970") && !endOnly.contains("1969"), endOnly)
            XCTAssertEqual(YoungFormatting.dateRange(nil, nil, locale: locale), "Time unavailable".localized)
        }
    }

    private func instant(_ minutes: Int) -> Date {
        Date(timeIntervalSince1970: Double(minutes * 60))
    }

    private func status(_ event: ServerYoungEvent, at minute: Int = 90) -> YoungEventStatus {
        YoungEventStatus(event, now: instant(minute))
    }

    func testConflictsUseClassesExamsAndActivitiesButNotDeadlines() throws {
        let events = try [event("class", start: 30, end: 90, intervals: [(30, 90)]),
                          event("exam", start: 150, end: 210, intervals: [(150, 210)]),
                          event("activity", start: 270, end: 330, intervals: [(270, 330)]),
                          event("todo", start: 390, end: 450, intervals: [(390, 450)]),
                          event("homework", start: 510, end: 570, intervals: [(510, 570)])]
        let personal = try [occupied("schedule", start: 60, end: 120, intervals: [(60, 120)]),
                            occupied("exam", start: 180, end: 240, intervals: [(180, 240)]),
                            occupied("young_event", start: 300, end: 360, intervals: [(300, 360)]),
                            occupied("todo", start: 420, end: 480, intervals: [(420, 480)]),
                            occupied("homework", start: 540, end: 600, intervals: [(540, 600)])]
        XCTAssertEqual(YoungFormatting.calendarConflicts(events: events, personal: personal),
                       Set(["class", "exam", "activity"]))
    }

    func testConflictIntervalsDecodeIndependentlyOfDisplayDates() throws {
        let activity = try event("known", start: nil, end: nil, intervals: [(60, 120)])
        let personal = try occupied("schedule", start: nil, end: nil, intervals: [(60, 120)])
        let expected = ServerCalendarConflictInterval(startAt: Date(timeIntervalSince1970: 3600),
                                                      endAt: Date(timeIntervalSince1970: 7200))
        XCTAssertEqual(activity.conflictIntervals, [expected])
        XCTAssertEqual(personal.conflictIntervals, [expected])
        XCTAssertEqual(YoungFormatting.calendarConflicts(events: [activity], personal: [personal]), Set(["known"]))
    }

    func testMissingAndEmptyConflictIntervalsDoNotFallBackToDisplayWindows() throws {
        let missingActivity = try event("missing")
        let emptyActivity = try event("empty", intervals: [])
        let knownActivity = try event("known", intervals: [(60, 120)])
        let missingPersonal = try occupied("schedule", start: 60, end: 120)
        let emptyPersonal = try occupied("exam", start: 60, end: 120, intervals: [])
        let knownPersonal = try occupied("schedule", start: 60, end: 120, intervals: [(60, 120)])
        XCTAssertNil(missingActivity.conflictIntervals)
        XCTAssertNil(missingPersonal.conflictIntervals)
        XCTAssertEqual(emptyActivity.conflictIntervals, [])
        XCTAssertEqual(emptyPersonal.conflictIntervals, [])
        XCTAssertTrue(YoungFormatting.calendarConflicts(events: [missingActivity, emptyActivity],
                                                        personal: [knownPersonal]).isEmpty)
        XCTAssertTrue(YoungFormatting.calendarConflicts(events: [knownActivity],
                                                        personal: [missingPersonal, emptyPersonal]).isEmpty)
    }

    func testActivityDisplayWindowsDoNotFillGapsBetweenKnownSlots() throws {
        let events = try [event("gap", start: 0, end: 240, intervals: [(0, 60), (180, 240)]),
                          event("overlap", start: 0, end: 240, intervals: [(0, 60), (90, 110)])]
        let personal = try [occupied("schedule", start: 90, end: 120, intervals: [(90, 120)])]
        XCTAssertEqual(YoungFormatting.calendarConflicts(events: events, personal: personal), Set(["overlap"]))
    }

    func testPersonalDisplayWindowsDoNotFillGapsBetweenKnownSlots() throws {
        let events = try [event("gap", start: 90, end: 120, intervals: [(90, 120)]),
                          event("overlap", start: 200, end: 220, intervals: [(200, 220)])]
        let personal = try [occupied("young_event", start: 0, end: 240, intervals: [(0, 60), (180, 240)])]
        XCTAssertEqual(YoungFormatting.calendarConflicts(events: events, personal: personal), Set(["overlap"]))
    }

    func testConflictsRequirePositiveHalfOpenIntervals() throws {
        let events = try [event("before", start: 0, end: 60, intervals: [(0, 60)]),
                          event("inside", start: 90, end: 100, intervals: [(90, 100)]),
                          event("after", start: 120, end: 180, intervals: [(120, 180)]),
                          event("point-at-start", start: 60, end: nil, intervals: []),
                          event("point-at-end", start: 120, end: nil, intervals: []),
                          event("zero-length", start: 90, end: 90, intervals: [(90, 90)]),
                          event("reversed", start: 100, end: 80, intervals: [(100, 80)])]
        let personal = try [occupied("schedule", start: 60, end: 120, intervals: [(60, 120)])]
        XCTAssertEqual(YoungFormatting.calendarConflicts(events: events, personal: personal), Set(["inside"]))
    }

    func testZeroLengthReversedAndUntimedPersonalIntervalsAreNotOccupiedTime() throws {
        let events = try [event("candidate", intervals: [(60, 120)])]
        let personal = try [occupied("young_event", start: 90, end: 90, intervals: [(90, 90)]),
                            occupied("exam", start: 100, end: 80, intervals: [(100, 80)]),
                            occupied("schedule", start: 60, end: 120, intervals: [(60, 120)], hasTime: false)]
        XCTAssertTrue(YoungFormatting.calendarConflicts(events: events, personal: personal).isEmpty)
    }

    func testKnownOvernightIntervalsCanEstablishConflicts() throws {
        let events = try [event("overnight", start: 930, end: 990, intervals: [(930, 990)]),
                          event("after", start: 1020, end: 1080, intervals: [(1020, 1080)])]
        let personal = try [occupied("exam", start: 960, end: 1020, intervals: [(960, 1020)], hasTime: true)]
        XCTAssertNotEqual(YoungCalendarDate.dateString(events[0].conflictIntervals![0].startAt),
                          YoungCalendarDate.dateString(events[0].conflictIntervals![0].endAt))
        XCTAssertEqual(YoungFormatting.calendarConflicts(events: events, personal: personal), Set(["overnight"]))
    }

    func testSubscribedActivityDoesNotConflictWithItself() throws {
        let events = try [event("same", intervals: [(60, 120)]),
                          event("other", start: 90, end: 150, intervals: [(90, 150)])]
        let personal = try [occupied("young_event", start: 60, end: 120, intervals: [(60, 120)], youngId: "same")]
        XCTAssertEqual(YoungFormatting.calendarConflicts(events: events, personal: personal), Set(["other"]))
    }

    private func event(
        _ id: String, start: Int? = 60, end: Int? = 120, intervals: [(Int, Int)]? = nil,
        status: String? = nil, active: Bool = true, activityCode: String? = nil, signupCode: String? = nil,
        requiresSignup: Bool? = nil, opens: Int? = nil, closes: Int? = nil, missing: Bool = false
    ) throws -> ServerYoungEvent {
        var value: [String: Any] = ["youngId": id, "name": id, "isActive": active,
                                    "upstreamOrganizerIds": [], "upstreamSponsorIds": [], "tagIds": [],
                                    "signupDepartmentIds": [], "allowedAttachmentTypes": []]
        value["startAt"] = start.map(timestamp)
        value["endAt"] = end.map(timestamp)
        value["conflictIntervals"] = intervals.map { $0.map { ["startAt": timestamp($0.0), "endAt": timestamp($0.1)] } }
        value["status"] = status
        value["signupStatusCode"] = signupCode
        value["activityStatusCode"] = activityCode
        value["requiresSignup"] = requiresSignup
        value["applyStartAt"] = opens.map(timestamp)
        value["applyEndAt"] = closes.map(timestamp)
        value["sourceMissing"] = missing
        return try decode(value)
    }

    private func occupied(
        _ type: String, start: Int?, end: Int?, intervals: [(Int, Int)]? = nil,
        youngId: String? = nil, hasTime: Bool? = nil
    ) throws -> ServerPersonalCalendarEvent {
        var value: [String: Any] = ["id": "\(type)-\(start ?? 0)", "type": type, "title": type, "url": "/workspace/calendar"]
        value["at"] = start.map(timestamp)
        value["endsAt"] = end.map(timestamp)
        value["conflictIntervals"] = intervals.map { $0.map { ["startAt": timestamp($0.0), "endAt": timestamp($0.1)] } }
        value["youngId"] = youngId
        value["hasTime"] = hasTime
        return try decode(value)
    }

    private func timestamp(_ minutes: Int) -> String {
        ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(minutes * 60)))
    }

    private func notification(kind: String, body: String, youngId: String? = nil) -> ServerYoungNotification {
        ServerYoungNotification(id: "notice", youngId: youngId, organizerId: nil, kind: kind, title: "Reminder",
                                body: body, createdAt: .distantPast, readAt: nil, expiresAt: nil)
    }

    private func decode<T: Decodable>(_ object: [String: Any]) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self, from: JSONSerialization.data(withJSONObject: object))
    }
}
