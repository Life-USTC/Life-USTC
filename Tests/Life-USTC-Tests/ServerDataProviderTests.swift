import EventKit
import SwiftData
import XCTest
@testable import Life_USTC

final class ServerDataProviderTests: XCTestCase {
    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    @MainActor
    func testExplicitMeetingDateWinsOverWeekPosition() async throws {
        let context = try makeContext()
        let client = makeClient()
        var detail = section(42, date: "2026-10-23T00:00:00+08:00", weekIndex: 1)
        var semester = try XCTUnwrap(detail["semester"] as? [String: Any])
        semester["endDate"] = "2026-10-22T00:00:00+08:00"
        detail["semester"] = semester
        stubSections([42: detail])

        try await ServerDataProvider.updateCurriculum(client: client, context: context)

        let lecture = try XCTUnwrap(context.fetch(FetchDescriptor<Lecture>()).first)
        XCTAssertEqual(lecture.startDate, date("2026-10-23T00:15:00Z"))
        XCTAssertEqual(lecture.endDate, date("2026-10-23T01:45:00Z"))
        XCTAssertEqual(lecture.location, "East 2201")
    }

    @MainActor
    func testEmbeddedRoomReachesTheTimetableWithoutFetchingIndividualMeetings() async throws {
        let context = try makeContext()
        var detail = section(42, date: "2026-12-13T16:00:00Z", weekIndex: nil)
        var meeting = try XCTUnwrap((detail["schedules"] as? [[String: Any]])?.first)
        meeting["customPlace"] = " "
        meeting["roomId"] = 4570
        meeting["room"] = ["id": 4570, "jwId": 47, "namePrimary": "GH-206", "code": "206"]
        meeting["startTime"] = "23:30"
        meeting["endTime"] = 30
        var invalid = meeting
        invalid["id"] = 410
        invalid["startTime"] = "pending"
        detail["schedules"] = [meeting, invalid]
        stubSections([42: detail])

        try await ServerDataProvider.updateCurriculum(client: makeClient(), context: context)

        let rows = try context.fetch(FetchDescriptor<Lecture>())
        XCTAssertEqual(rows.count, 1)
        let lecture = try XCTUnwrap(rows.first)
        XCTAssertEqual(lecture.location, "GH-206")
        XCTAssertEqual(lecture.startDate, date("2026-12-14T15:30:00Z"))
        XCTAssertEqual(lecture.endDate, date("2026-12-14T16:30:00Z"))
        XCTAssertEqual(MockURLProtocol.capturedRequests.map { $0.url?.path }, [
            "/api/workspace/subscriptions/current", "/api/catalog/sections/42",
        ])
    }

    @MainActor
    func testDateOnlyMeetingWithoutWeekIndexRemainsVisible() async throws {
        let context = try makeContext()
        stubSections([42: section(42, date: "2026-10-23", weekIndex: nil)])

        try await ServerDataProvider.updateCurriculum(client: makeClient(), context: context)

        let lectures = try context.fetch(FetchDescriptor<Lecture>())
        XCTAssertEqual(lectures.count, 1)
        XCTAssertEqual(lectures.first?.startDate, date("2026-10-23T00:15:00Z"))
    }

    @MainActor
    func testUndatedMeetingsUseSundayWeeksAndInclusiveSemesterBounds() async throws {
        let context = try makeContext()
        var detail = section(42, date: "2026-09-01", weekIndex: 1)
        var semester = try XCTUnwrap(detail["semester"] as? [String: Any])
        semester["startDate"] = "2026-09-01T00:00:00+08:00"
        semester["endDate"] = "2026-09-07T00:00:00+08:00"
        detail["semester"] = semester
        let template = try XCTUnwrap((detail["schedules"] as? [[String: Any]])?.first)
        detail["schedules"] = [(1, 1), (1, 2), (1, 7), (2, 1), (2, 2), (2, 7), (3, 7), (0, 3), (1, 0), (1, 8)].enumerated().map { index, position in
            var meeting = template
            meeting["id"] = 300 + index
            meeting["date"] = NSNull()
            meeting["weekIndex"] = position.0
            meeting["weekday"] = position.1
            return meeting
        }
        stubSections([42: detail])

        try await ServerDataProvider.updateCurriculum(client: makeClient(), context: context)

        let starts = try context.fetch(FetchDescriptor<Lecture>()).map(\.startDate).sorted()
        XCTAssertEqual(starts, [
            date("2026-09-01T00:15:00Z"), date("2026-09-06T00:15:00Z"), date("2026-09-07T00:15:00Z"),
        ])
    }

    @MainActor
    func testUndatedMeetingWithoutSemesterEndRetainsLaterTeachingWeek() async throws {
        let context = try makeContext()
        var detail = section(42, date: "2026-09-01", weekIndex: 4)
        var semester = try XCTUnwrap(detail["semester"] as? [String: Any])
        semester["startDate"] = "2026-09-01T00:00:00+08:00"
        semester["endDate"] = NSNull()
        detail["semester"] = semester
        var meeting = try XCTUnwrap((detail["schedules"] as? [[String: Any]])?.first)
        meeting["date"] = NSNull()
        meeting["weekday"] = 3
        detail["schedules"] = [meeting]
        stubSections([42: detail])

        try await ServerDataProvider.updateCurriculum(client: makeClient(), context: context)

        let lectures = try context.fetch(FetchDescriptor<Lecture>())
        XCTAssertEqual(lectures.count, 1)
        XCTAssertEqual(lectures.first?.startDate, date("2026-09-23T00:15:00Z"))
    }

    @MainActor
    func testOfficialSundayWeekMapsEveryStoredAPIWeekday() async throws {
        let context = try makeContext()
        var detail = section(42, date: "2026-08-30", weekIndex: 1)
        var semester = try XCTUnwrap(detail["semester"] as? [String: Any])
        semester["startDate"] = "2026-08-30T00:00:00+08:00"
        semester["endDate"] = "2026-09-05T00:00:00+08:00"
        detail["semester"] = semester
        let template = try XCTUnwrap((detail["schedules"] as? [[String: Any]])?.first)
        detail["schedules"] = (1...7).map { weekday in
            var meeting = template
            meeting["id"] = 300 + weekday
            meeting["date"] = NSNull()
            meeting["weekday"] = weekday
            meeting["customPlace"] = "weekday-\(weekday)"
            return meeting
        }
        stubSections([42: detail])

        try await ServerDataProvider.updateCurriculum(client: makeClient(), context: context)

        let lectures = try context.fetch(FetchDescriptor<Lecture>())
        let starts = Dictionary(uniqueKeysWithValues: lectures.map { ($0.location, $0.startDate) })
        XCTAssertEqual(starts, [
            "weekday-1": date("2026-08-31T00:15:00Z"),
            "weekday-2": date("2026-09-01T00:15:00Z"),
            "weekday-3": date("2026-09-02T00:15:00Z"),
            "weekday-4": date("2026-09-03T00:15:00Z"),
            "weekday-5": date("2026-09-04T00:15:00Z"),
            "weekday-6": date("2026-09-05T00:15:00Z"),
            "weekday-7": date("2026-08-30T00:15:00Z"),
        ])
    }

    @MainActor
    func testLastTeachingRowDoesNotCreateMeetingsAfterStoredFridayEnd() async throws {
        let context = try makeContext()
        var detail = section(42, date: "2026-08-30", weekIndex: 1)
        var semester = try XCTUnwrap(detail["semester"] as? [String: Any])
        semester["startDate"] = "2026-08-30T00:00:00+08:00"
        semester["endDate"] = "2027-01-15T00:00:00+08:00"
        detail["semester"] = semester
        let template = try XCTUnwrap((detail["schedules"] as? [[String: Any]])?.first)
        detail["schedules"] = [(1, 7), (20, 7), (20, 5), (20, 6), (21, 7)].enumerated().map { index, position in
            var meeting = template
            meeting["id"] = 300 + index
            meeting["date"] = NSNull()
            meeting["weekIndex"] = position.0
            meeting["weekday"] = position.1
            return meeting
        }
        stubSections([42: detail])

        try await ServerDataProvider.updateCurriculum(client: makeClient(), context: context)

        XCTAssertEqual(try context.fetch(FetchDescriptor<Lecture>()).map(\.startDate).sorted(), [
            date("2026-08-30T00:15:00Z"), date("2027-01-10T00:15:00Z"), date("2027-01-15T00:15:00Z"),
        ])
    }

    @MainActor
    func testOfferingsOfOneCourseKeepDistinctIdentityAndSemesters() async throws {
        let context = try makeContext()
        stubSections([
            42: section(42, semesterID: 1, date: "2026-10-23", weekIndex: nil),
            43: section(43, semesterID: 2, date: "2026-10-24", weekIndex: nil),
        ])

        try await ServerDataProvider.updateCurriculum(client: makeClient(), context: context)

        let courses = try context.fetch(FetchDescriptor<Course>())
        XCTAssertEqual(Set(courses.map(\.jw_id)), [42, 43])
        XCTAssertEqual(Set(courses.compactMap { $0.semester?.jw_id }), ["101", "102"])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Lecture>()), 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Curriculum>()), 1)
    }

    @MainActor
    func testSuccessfulEmptySubscriptionsRemoveOldLearningSnapshot() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        stubSections([:])
        let client = makeClient()

        try await ServerDataProvider.refreshLearningData(client: client, context: context)

        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Course>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Lecture>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Semester>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Exam>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Curriculum>()), 0)
    }

    @MainActor
    func testPartialDetailFailurePreservesLastCurriculumAndExamSnapshot() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        stubSections([
            42: section(42, date: "2026-10-23", weekIndex: 1),
            43: section(43, date: "2026-10-24", weekIndex: 1),
        ], failingSection: 43)
        let client = makeClient()

        do {
            try await ServerDataProvider.refreshLearningData(client: client, context: context)
            XCTFail("An incomplete snapshot must fail without committing its successful prefix")
        } catch {}

        XCTAssertEqual(try context.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<Exam>()).map(\.courseName), ["Cached exam"])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Lecture>()), 1)
    }

    @MainActor
    func testCombinedRefreshFetchesOnceAndMakesExamAndCourseVisibleToReaders() async throws {
        let reader = try makeContext()
        try seedLearningSnapshot(reader)
        let writer = ModelContext(reader.container)
        var detail = section(42, date: "2026-10-23", weekIndex: nil)
        detail["exams"] = [["id": 501, "examDate": "2026-12-23", "startTime": 900, "endTime": 1100]]
        stubSections([42: detail])

        try await ServerDataProvider.refreshLearningData(client: makeClient(), context: writer)

        XCTAssertEqual(try reader.fetch(FetchDescriptor<Course>()).map(\.jw_id), [42])
        let exam = try XCTUnwrap(reader.fetch(FetchDescriptor<Exam>()).first)
        XCTAssertEqual(exam.courseName, "Calculus")
        XCTAssertEqual(exam.startDate, date("2026-12-23T01:00:00Z"))
        XCTAssertEqual(MockURLProtocol.capturedRequests.map { $0.url!.path }, [
            "/api/workspace/subscriptions/current", "/api/catalog/sections/42",
        ])
    }

    @MainActor
    func testStandaloneCacheUsesOneExamPageAcrossTwentyActiveSections() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        stubExamPages(total: 20)
        try await ServerDataProvider.updateExams(client: makeClient(), context: context)

        XCTAssertEqual(MockURLProtocol.capturedRequests.compactMap { $0.url?.path }, [
            "/api/workspace/subscriptions/current", "/api/workspace/exams",
        ])
        let records = try context.fetch(FetchDescriptor<Exam>())
        XCTAssertEqual(Set(records.map(\.lessonCode)), Set((1...20).map { "MATH.\($0)" }))
        let first = try XCTUnwrap(records.first { $0.lessonCode == "MATH.1" })
        XCTAssertEqual(first.courseName, "Calculus")
        XCTAssertEqual(first.typeName, "Final")
        XCTAssertEqual(first.classRoomName, "A101")
        XCTAssertEqual(first.detailText, "Written")
        XCTAssertEqual(first.publishedStart, date("2027-01-08T23:00:00+08:00"))
        XCTAssertEqual(first.publishedEnd, date("2027-01-09T01:00:00+08:00"))
        XCTAssertEqual(try context.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
    }

    @MainActor
    func testStandaloneCacheCollectsEveryPageAndRetainsRetiredSections() async throws {
        let context = try makeContext()
        stubExamPages(total: 101, retired: true)
        try await ServerDataProvider.updateExams(client: makeClient(), context: context)

        XCTAssertEqual(MockURLProtocol.capturedRequests.compactMap { $0.url?.path }, [
            "/api/workspace/subscriptions/current", "/api/workspace/exams",
            "/api/workspace/exams", "/api/catalog/sections/999",
        ])
        let records = try context.fetch(FetchDescriptor<Exam>())
        XCTAssertEqual(records.count, 102)
        XCTAssertEqual(records.filter { $0.lessonCode == "MATH.999" }.count, 1)
        let last = try XCTUnwrap(records.first { $0.classRoomName == "A201" })
        XCTAssertNil(last.publishedEnd)
    }

    @MainActor
    func testIncompleteOrFailedExamPagePreservesTheLastCache() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        for problem in ExamPageProblem.allCases {
            MockURLProtocol.reset()
            stubExamPages(total: 101, retired: true, problem: problem)
            do {
                try await ServerDataProvider.updateExams(client: makeClient(), context: context)
                XCTFail("Invalid page should not replace the cache: \(problem)")
            } catch {}
            XCTAssertEqual(MockURLProtocol.capturedRequests.count, problem.affectsHistory ? 4 : 3)
            XCTAssertEqual(try context.fetch(FetchDescriptor<Exam>()).map(\.courseName), ["Cached exam"])
        }
    }

    @MainActor
    func testAccountChangeDuringTheLastExamPagePreventsACacheWrite() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        let client = makeClient()
        stubExamPages(total: 101) {
            client.clearTokens()
            client.accessToken = "different-owner"
        }
        do {
            try await ServerDataProvider.updateExams(client: client, context: context)
            XCTFail("A stale account must never replace the exam cache")
        } catch is CancellationError {}
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 3)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Exam>()).map(\.courseName), ["Cached exam"])
    }

    func testStaleExamReaderCannotSendARequestAsTheNewAccount() async throws {
        let client = makeClient()
        let oldRevision = client.sessionRevision
        client.clearTokens()
        client.accessToken = "new-owner"
        do {
            _ = try await client.fetchAllSubscribedExams(expectedRevision: oldRevision)
            XCTFail("An outdated reader cannot use a newer token")
        } catch is CancellationError {}
        XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)
    }

    @MainActor
    func testEmptyExamSubscriptionsNeedNoDetailOrExamRequests() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        stubSections([:])
        try await ServerDataProvider.updateExams(client: makeClient(), context: context)
        XCTAssertEqual(MockURLProtocol.capturedRequests.compactMap { $0.url?.path }, ["/api/workspace/subscriptions/current"])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Exam>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Course>()), 1)
    }

    @MainActor
    func testCachedExamClocksSurviveStorageAndCalendarExport() async throws {
        let reader = try makeContext()
        var detail = section(42, date: "2026-10-23", weekIndex: nil)
        detail["exams"] = [
            ["id": 801, "examDate": "2027-01-08", "startTime": 2300, "endTime": 100],
            ["id": 802, "examDate": "2027-01-09", "startTime": 1400],
            ["id": 803, "examDate": "2027-01-10"],
            ["id": 804, "examDate": "2027-01-11", "endTime": 900],
            ["id": 805, "startTime": 900, "endTime": 1100]
        ] as [[String: Any]]
        stubSections([42: detail])
        try await ServerDataProvider.refreshLearningData(client: makeClient(), context: ModelContext(reader.container))
        let exams = try reader.fetch(FetchDescriptor<Exam>(sortBy: [SortDescriptor(\.startDate)]))
        XCTAssertEqual(exams.count, 4, "An undated exam must stay out of the dated widget cache")
        guard exams.count == 4 else { return }

        let midnight = date("2027-01-09T00:00:00+08:00")
        let store = EKEventStore()
        let overnight = exams[0]
        XCTAssertEqual(overnight.publishedStart, midnight.addingTimeInterval(-3600))
        XCTAssertEqual(overnight.publishedEnd, midnight.addingTimeInterval(3600))
        XCTAssertFalse(overnight.isFinished(at: midnight.addingTimeInterval(1800)))
        XCTAssertTrue(overnight.isFinished(at: midnight.addingTimeInterval(3600)))
        let timedEvent = EKEvent(eventStore: store)
        try CalendarEventFactory.applySchedule(of: overnight, to: timedEvent)
        XCTAssertFalse(timedEvent.isAllDay)
        XCTAssertEqual(timedEvent.startDate, overnight.publishedStart)
        XCTAssertEqual(timedEvent.endDate, overnight.publishedEnd)

        XCTAssertEqual(exams[1].publishedStart, date("2027-01-09T14:00:00+08:00"))
        XCTAssertNil(exams[1].publishedEnd)
        XCTAssertNil(exams[2].publishedStart)
        XCTAssertNil(exams[2].publishedEnd)
        XCTAssertNil(exams[3].publishedStart)
        XCTAssertEqual(exams[3].publishedEnd, date("2027-01-11T09:00:00+08:00"))
        for exam in exams.dropFirst() {
            let day = ProductCalendar.dayRange(containing: exam.startDate)
            let event = EKEvent(eventStore: store)
            try CalendarEventFactory.applySchedule(of: exam, to: event)
            XCTAssertTrue(event.isAllDay)
            XCTAssertNil(event.timeZone)
            let fields: Set<Calendar.Component> = [.year, .month, .day]
            let campusDate = ProductCalendar.calendar.dateComponents(fields, from: exam.startDate)
            let local = Calendar(identifier: .gregorian)
            XCTAssertEqual(local.dateComponents(fields, from: try XCTUnwrap(event.startDate)), campusDate)
            XCTAssertEqual(local.dateComponents(fields, from: try XCTUnwrap(event.endDate)), campusDate)
            XCTAssertEqual(event.notes, exam.clock.displayText)
            XCTAssertFalse(exam.clock.displayText.contains("00:00"))
            if exam.publishedEnd == nil {
                XCTAssertFalse(exam.isFinished(at: day.upperBound.addingTimeInterval(-0.002)))
                XCTAssertTrue(exam.isFinished(at: day.upperBound.addingTimeInterval(-0.001)))
            }
        }
    }

    @MainActor
    func testLegacyExamCacheDoesNotPublishAmbiguousMidnight() async throws {
        let reader = try makeContext()
        let writer = ModelContext(reader.container)
        let day = date("2027-01-08T00:00:00+08:00")
        let midnight = date("2027-01-09T00:00:00+08:00")
        let record = Exam(
            lessonCode: "A", courseName: "Course", typeName: "Exam",
            startDate: day, endDate: day, classRoomName: "", classRoomBuildingName: "",
            classRoomDistrict: "", description: ""
        )
        XCTAssertEqual(record.publishedStart, day)
        XCTAssertEqual(record.publishedEnd, day)

        // A store created before the presence flags has neither value.
        record.hasStartTime = nil
        record.hasEndTime = nil
        writer.insert(record)
        try writer.save()
        let exam = try XCTUnwrap(try reader.fetch(FetchDescriptor<Exam>()).first)
        XCTAssertNil(exam.publishedStart)
        XCTAssertNil(exam.publishedEnd)
        XCTAssertFalse(exam.isFinished(at: midnight.addingTimeInterval(-1)))

        exam.startDate = midnight.addingTimeInterval(-3600)
        exam.endDate = day.addingTimeInterval(3600)
        let end = midnight.addingTimeInterval(3600)
        XCTAssertEqual(exam.publishedEnd, end)
        XCTAssertEqual([exam].staged(showFinishedExams: false, at: midnight).count, 1)
        XCTAssertTrue([exam].staged(showFinishedExams: false, at: end).isEmpty)
    }

    func testExamPreferencesKeepUpcomingAndFinishedGroupsSeparate() {
        let now = date("2027-01-08T12:00:00+08:00")
        func exam(_ name: String, offset: TimeInterval) -> Exam {
            Exam(
                lessonCode: name, courseName: name, typeName: "Exam",
                startDate: now.addingTimeInterval(offset), endDate: now.addingTimeInterval(offset + 60),
                classRoomName: "", classRoomBuildingName: "", classRoomDistrict: "", description: ""
            )
        }
        let exams = [
            exam("Optional next", offset: 60), exam("Recent", offset: -600),
            exam("Next", offset: 600), exam("Optional prior", offset: -120), exam("Older", offset: -900),
        ]
        let words = [" Optional ", "", "Optional"]
        XCTAssertEqual(exams.staged(at: now, showLast: words).map(\.courseName),
                       ["Next", "Optional next", "Recent", "Older", "Optional prior"])
        XCTAssertEqual(exams.staged(showFinishedExams: false, at: now, showLast: words).map(\.courseName),
                       ["Next", "Optional next"])
        XCTAssertEqual(exams.staged(at: now).map(\.courseName),
                       ["Optional next", "Next", "Optional prior", "Recent", "Older"])
    }

    @MainActor
    func testRepeatedNonemptySnapshotReplacesMatchingKeysAndRemovesOldRelationships() async throws {
        let context = try makeContext()
        let client = makeClient()
        var first = section(42, date: "2026-10-23", weekIndex: nil)
        var extraMeeting = try XCTUnwrap((first["schedules"] as? [[String: Any]])?.first)
        extraMeeting["id"] = 999
        extraMeeting["date"] = "2026-10-24"
        first["schedules"] = (first["schedules"] as? [[String: Any]] ?? []) + [extraMeeting]
        first["exams"] = [
            ["id": 501, "examDate": "2026-12-23", "startTime": 900, "endTime": 1100],
            ["id": 502, "examDate": "2026-12-24", "startTime": 900, "endTime": 1100],
        ]
        var removed = section(43, date: "2026-10-25", weekIndex: nil)
        removed["exams"] = [["id": 503, "examDate": "2026-12-25", "startTime": 900, "endTime": 1100]]
        stubSections([42: first, 43: removed])
        try await ServerDataProvider.refreshLearningData(client: client, context: ModelContext(context.container))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Course>()), 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Lecture>()), 3)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Exam>()), 3)

        var replacement = section(42, date: "2026-10-26", weekIndex: nil)
        replacement["exams"] = [["id": 501, "examDate": "2026-12-26", "startTime": 1300, "endTime": 1500]]
        stubSections([42: replacement])
        try await ServerDataProvider.refreshLearningData(client: client, context: ModelContext(context.container))

        let reader = ModelContext(context.container)
        let curriculum = try XCTUnwrap(reader.fetch(FetchDescriptor<Curriculum>()).first)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Curriculum>()), 1)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Semester>()), 1)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Course>()), 1)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Lecture>()), 1)
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Exam>()), 1)
        XCTAssertEqual(curriculum.semesters.map(\.jw_id), ["101"])
        let semester = try XCTUnwrap(curriculum.semesters.first)
        XCTAssertEqual(semester.courses.map(\.jw_id), [42])
        let course = try XCTUnwrap(semester.courses.first)
        XCTAssertEqual(course.lectures.count, 1)
        XCTAssertEqual(course.lectures.first?.course?.jw_id, 42)
        XCTAssertEqual(course.lectures.first?.startDate, date("2026-10-26T00:15:00Z"))
        XCTAssertEqual(try reader.fetch(FetchDescriptor<Exam>()).first?.startDate, date("2026-12-26T05:00:00Z"))
    }

    @MainActor
    func testAnonymousColdStartClearsOnlyPreviousLearningSnapshot() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        try seedIndependentData(context)
        let client = makeClient()
        client.clearTokens()
        let account = ServerAccountStore(client: client, learningContext: context, isPresentingDemo: { false })

        XCTAssertNil(account.calendarExportSession)
        await account.loadUser()

        XCTAssertNotNil(account.calendarExportSession)
        try assertNoLearningSnapshot(context)
        try assertIndependentDataRemains(context)
        XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)
        XCTAssertNil(account.user)
    }

    @MainActor
    func testRelaunchMigratesPreviousStoreAndKeepsConfirmedLocalLearningOffline() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = "LearningLaunch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = makeClient()
        client.clearTokens()

        func open(_ schema: Schema) throws -> ModelContext {
            let config = ModelConfiguration(schema: schema, url: folder.appendingPathComponent("learning.store"),
                                            cloudKitDatabase: .none)
            return ModelContext(try ModelContainer(for: schema, configurations: [config]))
        }
        try autoreleasepool {
            let previous = try open(Schema([
                Curriculum.self, Semester.self, Course.self, Lecture.self, Exam.self,
                Homework.self, ScoreSheet.self, ScoreEntry.self, FeedSource.self, Feed.self,
            ]))
            try seedLearningSnapshot(previous)
            try seedIndependentData(previous)
        }
        try autoreleasepool {
            let upgraded = try open(SwiftDataStack.schema)
            XCTAssertEqual(try upgraded.fetchCount(FetchDescriptor<Course>()), 1)
            XCTAssertEqual(try upgraded.fetchCount(FetchDescriptor<Exam>()), 1)
            XCTAssertEqual(try upgraded.fetchCount(FetchDescriptor<LocalLearningReceipt>()), 0)
            let first = ServerAccountStore(client: client, learningContext: upgraded,
                                           isPresentingDemo: { false }, resetStore: defaults)
            first.onSessionChanged()
            XCTAssertNil(USTCLearningSession.current(in: defaults))
            try assertNoLearningSnapshot(upgraded)
            try assertIndependentDataRemains(upgraded)

            let local = USTCLearningSession.forImport(in: defaults)
            try LocalLearningReceipt.beginImport(session: local, in: upgraded)
            try seedLearningSnapshot(upgraded)
        }

        let restored = try open(SwiftDataStack.schema)
        let account = ServerAccountStore(client: client, learningContext: restored,
                                         isPresentingDemo: { false }, resetStore: defaults)
        XCTAssertNil(account.calendarExportSession)
        await account.loadUser()
        XCTAssertNotNil(account.calendarExportSession)
        XCTAssertNil(account.error)
        XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)
        let course = try XCTUnwrap(restored.fetch(FetchDescriptor<Course>()).first)
        XCTAssertEqual(course.semester?.jw_id, "old-term")
        XCTAssertEqual(course.lectures.map(\.name), ["Cached lecture"])
        XCTAssertEqual(try restored.fetch(FetchDescriptor<Exam>()).map(\.courseName), ["Cached exam"])
        try assertIndependentDataRemains(restored)
    }

    @MainActor
    func testRelaunchNeverClaimsAnUnknownChangedOrAmbiguousUniversitySession() throws {
        enum Change: CaseIterable { case missing, changed, duplicate, server }
        for change in Change.allCases {
            let context = try makeContext()
            let suite = "LearningLaunch.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let local = USTCLearningSession.forImport(in: defaults)
            try LocalLearningReceipt.beginImport(session: local, in: context)
            try seedLearningSnapshot(context)
            let client = makeClient()
            if change != .server { client.clearTokens() }
            switch change {
            case .missing:
                USTCLearningSession.invalidate(in: defaults)
            case .changed:
                USTCLearningSession.invalidate(in: defaults)
                _ = USTCLearningSession.forImport(in: defaults)
            case .duplicate:
                context.insert(LocalLearningReceipt(session: local))
                try context.save()
            case .server:
                break
            }
            let account = ServerAccountStore(client: client, learningContext: context,
                                             isPresentingDemo: { false }, resetStore: defaults)
            account.onSessionChanged()
            if change == .missing { XCTAssertNil(USTCLearningSession.current(in: defaults)) }
            try assertNoLearningSnapshot(context)
        }
    }

    @MainActor
    func testProductionReceiptWhileShowingDemoCannotOverrideSessionChangesOrPendingReset() throws {
        let suite = "LearningLaunch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let production = try makeContext()
        let demo = try makeContext()
        let local = USTCLearningSession.forImport(in: defaults)
        try LocalLearningReceipt.beginImport(session: local, in: production)
        try seedLearningSnapshot(production)
        try seedIndependentData(production)
        try seedLearningSnapshot(demo)
        let client = makeClient()
        client.clearTokens()
        var presentingDemo = true
        let account = ServerAccountStore(
            client: client, learningContext: production, isPresentingDemo: { presentingDemo },
            resetStore: defaults, clearLearningData: { _ in throw CocoaError(.fileWriteNoPermission) }
        )
        account.onSessionChanged()
        XCTAssertNil(account.error)
        XCTAssertEqual(try production.fetchCount(FetchDescriptor<Exam>()), 1)
        account.logout()
        XCTAssertNotNil(account.error)
        XCTAssertNotNil(account.calendarExportSession)
        presentingDemo = false
        XCTAssertNil(account.calendarExportSession)

        let relaunched = ServerAccountStore(client: client, learningContext: production,
                                            isPresentingDemo: { false }, resetStore: defaults)
        relaunched.onSessionChanged()
        try assertNoLearningSnapshot(production)
        try assertIndependentDataRemains(production)
        XCTAssertNotNil(relaunched.calendarExportSession)
        XCTAssertEqual(try demo.fetchCount(FetchDescriptor<Course>()), 1)
        XCTAssertEqual(try demo.fetchCount(FetchDescriptor<Exam>()), 1)
    }

    @MainActor
    func testTemporaryReceiptReadFailureBlocksExportWithoutLosingTheSnapshot() async throws {
        let suite = "LearningLaunch.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let context = try makeContext()
        let client = makeClient()
        client.clearTokens()
        let local = USTCLearningSession.forImport(in: defaults)
        try LocalLearningReceipt.beginImport(session: local, in: context)
        try seedLearningSnapshot(context)
        var reads = 0
        let account = ServerAccountStore(
            client: client, learningContext: context, isPresentingDemo: { false }, resetStore: defaults,
            canReuseLearningData: { signedIn, session, reader in
                reads += 1
                if reads == 1 { throw CocoaError(.fileReadNoPermission) }
                return try ServerDataProvider.canReuseOnLaunch(signedIn: signedIn, localSession: session, context: reader)
            }
        )
        await account.loadUser()
        XCTAssertNil(account.calendarExportSession)
        XCTAssertNotNil(account.error)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Exam>()), 1)
        await account.loadUser()
        XCTAssertNil(account.error)
        XCTAssertNotNil(account.calendarExportSession)
        XCTAssertEqual(reads, 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Exam>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Course>()), 1)
    }

    @MainActor
    func testStandaloneServerRefreshNeverAdoptsTheOtherHalfOfALocalSnapshot() async throws {
        for updateExams in [false, true] {
            let context = try makeContext()
            let session = UUID()
            try LocalLearningReceipt.beginImport(session: session, in: context)
            try seedLearningSnapshot(context)
            try seedIndependentData(context)
            let client = makeClient()
            stubSections([42: section(42, date: "2026-10-23", weekIndex: nil)], failingSection: 42)
            do {
                try await ServerDataProvider.refreshLearningData(client: client, context: context)
                XCTFail("The failed server read cannot take over the existing local snapshot")
            } catch {
                XCTAssertTrue(try ServerDataProvider.canReuseOnLaunch(
                    signedIn: false, localSession: session, context: context
                ))
            }
            stubSections([:])
            if updateExams {
                try await ServerDataProvider.updateExams(client: client, context: context)
            } else {
                try await ServerDataProvider.updateCurriculum(client: client, context: context)
            }
            try assertNoLearningSnapshot(context)
            try assertIndependentDataRemains(context)
        }
    }

    @MainActor
    func testFailedCacheResetBlocksLocalExportsUntilRetryAndKeepsDemoSeparate() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        let client = makeClient()
        client.clearTokens()
        var showingDemo = false
        var canClear = false
        let account = ServerAccountStore(
            client: client, learningContext: context, isPresentingDemo: { showingDemo },
            clearLearningData: { target in
                guard canClear else { throw CocoaError(.fileWriteNoPermission) }
                try ServerDataProvider.clearCachedLearningData(context: target)
            }
        )

        await account.loadUser()
        XCTAssertNotNil(account.error)
        XCTAssertNil(account.calendarExportSession)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Exam>()), 1)
        showingDemo = true
        let demo = try XCTUnwrap(account.calendarExportSession)
        showingDemo = false
        XCTAssertNil(account.calendarExportSession)

        canClear = true
        await account.loadUser()
        XCTAssertNil(account.error)
        XCTAssertNotEqual(try XCTUnwrap(account.calendarExportSession), demo)
        try assertNoLearningSnapshot(context)
    }

    @MainActor
    func testPendingResetSurvivesRelaunchAndProfileLoadUntilCompleteRefresh() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        let suite = "LearningReset.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let cannotClear: @MainActor (ModelContext?) throws -> Void = { _ in
            throw CocoaError(.fileWriteNoPermission)
        }
        let previous = ServerAccountStore(
            client: makeClient(), learningContext: context, isPresentingDemo: { false },
            resetStore: defaults, clearLearningData: cannotClear
        )
        previous.logout()
        XCTAssertNil(previous.calendarExportSession)

        let client = makeClient()
        let next = ServerAccountStore(
            client: client, learningContext: context, isPresentingDemo: { false },
            resetStore: defaults, clearLearningData: cannotClear
        )
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
             Data(#"{"id":"next-owner"}"#.utf8))
        }
        await next.loadUser()
        XCTAssertEqual(next.user?.id, "next-owner")
        XCTAssertNil(next.calendarExportSession)

        stubSections([42: section(42, date: "2026-10-23", weekIndex: nil)], failingSection: 42)
        await next.refreshLearningData()
        XCTAssertNotNil(next.learningSyncError)
        XCTAssertNil(next.calendarExportSession)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Exam>()), 1)

        stubSections([:])
        await next.refreshLearningData()
        try assertNoLearningSnapshot(context)
        XCTAssertNotNil(next.calendarExportSession)
        XCTAssertTrue(defaults.persistentDomain(forName: suite)?.isEmpty ?? true)
        client.clearTokens()
        XCTAssertNil(next.calendarExportSession, "The session notification may still be pending")
    }

    @MainActor
    func testSignedInColdStartPreservesOfflineLearningSnapshot() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        let account = ServerAccountStore(client: makeClient(), learningContext: context, isPresentingDemo: { false })
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!,
             Data(#"{"error":"Offline fixture"}"#.utf8))
        }

        await account.loadUser()

        XCTAssertNil(account.calendarExportSession, "An offline profile cannot establish calendar ownership")
        XCTAssertEqual(try context.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<Exam>()).map(\.courseName), ["Cached exam"])
        XCTAssertEqual(account.error, "Offline fixture")
    }

    @MainActor
    func testTemporaryTokenRefreshFailurePreservesLearningSnapshotAndCanRetry() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        let client = makeClient()
        client.refreshToken = "valid-refresh"
        let revision = client.sessionRevision
        let account = ServerAccountStore(client: client, learningContext: context, isPresentingDemo: { false })
        MockURLProtocol.requestHandler = { request in
            let status = request.url?.path.hasSuffix("/token") == true ? 503 : 401
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"error":"server_error"}"#.utf8))
        }

        await account.loadUser()

        XCTAssertTrue(account.isAuthenticated)
        XCTAssertEqual(client.accessToken, "fixture-access-token")
        XCTAssertEqual(client.refreshToken, "valid-refresh")
        XCTAssertEqual(client.sessionRevision, revision)
        XCTAssertNotNil(account.error)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<Exam>()).map(\.courseName), ["Cached exam"])
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Lecture>()), 1)
        XCTAssertEqual(MockURLProtocol.capturedRequests.map { $0.url!.path }, [
            "/api/account/profile", "/api/auth/oauth2/token",
        ])

        MockURLProtocol.requestHandler = { request in
            if request.url?.path.hasSuffix("/token") == true {
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                        Data(#"{"access_token":"renewed-access","refresh_token":"renewed-refresh","token_type":"Bearer"}"#.utf8))
            }
            let status = request.value(forHTTPHeaderField: "Authorization") == "Bearer renewed-access" ? 200 : 401
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"id":"fixture-student","name":"Student"}"#.utf8))
        }

        await account.loadUser()

        XCTAssertEqual(account.user?.id, "fixture-student")
        XCTAssertNil(account.error)
        XCTAssertEqual(client.accessToken, "renewed-access")
        XCTAssertEqual(client.refreshToken, "renewed-refresh")
        XCTAssertEqual(client.sessionRevision, revision)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<Exam>()).map(\.courseName), ["Cached exam"])
    }

    @MainActor
    func testInvalidRefreshGrantClearsSessionAndOnlyLearningSnapshot() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        try seedIndependentData(context)
        let client = makeClient()
        client.refreshToken = "revoked-refresh"
        let revision = client.sessionRevision
        let account = ServerAccountStore(client: client, learningContext: context, isPresentingDemo: { false })
        MockURLProtocol.requestHandler = { request in
            let status = request.url?.path.hasSuffix("/token") == true ? 400 : 401
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"error":"invalid_grant","error_description":"The refresh token no longer has an active user grant."}"#.utf8))
        }

        await account.loadUser()

        XCTAssertFalse(account.isAuthenticated)
        XCTAssertTrue(client.accessToken.isEmpty)
        XCTAssertTrue(client.refreshToken.isEmpty)
        XCTAssertNotEqual(client.sessionRevision, revision)
        XCTAssertNil(account.user)
        try assertNoLearningSnapshot(context)
        try assertIndependentDataRemains(context)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)
    }

    @MainActor
    func testDemoModeSkipsLiveRefreshAndResumesAfterLeavingDemo() async throws {
        let production = try makeContext()
        let demo = try makeContext()
        try seedLearningSnapshot(production)
        try seedLearningSnapshot(demo)
        var showingDemo = true
        let account = ServerAccountStore(client: makeClient(), learningContext: production,
                                         isPresentingDemo: { showingDemo })
        stubSections([42: section(42, date: "2026-10-23", weekIndex: nil)])

        await account.refreshLearningData()

        XCTAssertEqual(try production.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
        XCTAssertEqual(try demo.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
        XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)

        showingDemo = false
        await account.refreshLearningData()

        XCTAssertEqual(try production.fetch(FetchDescriptor<Course>()).map(\.jw_id), [42])
        XCTAssertEqual(try demo.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
    }

    @MainActor
    func testLogoutWhileShowingDemoClearsProductionCacheAndPreservesOtherSources() throws {
        let production = try makeContext()
        let demo = try makeContext()
        try seedLearningSnapshot(production)
        try seedIndependentData(production)
        try seedLearningSnapshot(demo)
        let account = ServerAccountStore(client: makeClient(), learningContext: production, isPresentingDemo: { true })

        account.logout()

        try assertNoLearningSnapshot(production)
        try assertIndependentDataRemains(production)
        XCTAssertEqual(try demo.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
        XCTAssertEqual(try demo.fetch(FetchDescriptor<Exam>()).map(\.courseName), ["Cached exam"])
        XCTAssertFalse(account.isAuthenticated)
    }

    @MainActor
    func testBackendChangeWhileShowingDemoClearsProductionCache() throws {
        let production = try makeContext()
        let demo = try makeContext()
        try seedLearningSnapshot(production)
        try seedIndependentData(production)
        try seedLearningSnapshot(demo)
        let client = makeClient()
        let account = ServerAccountStore(client: client, learningContext: production, isPresentingDemo: { true })
        let previousBackend = UserDefaults.standard.object(forKey: "serverBaseURL")
        defer { UserDefaults.standard.set(previousBackend, forKey: "serverBaseURL") }

        client.reconfigure(baseURL: URL(string: "https://another.example.test")!)
        account.onBackendChanged()

        try assertNoLearningSnapshot(production)
        try assertIndependentDataRemains(production)
        XCTAssertEqual(try demo.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
        XCTAssertEqual(try demo.fetch(FetchDescriptor<Exam>()).map(\.courseName), ["Cached exam"])
    }

    @MainActor
    func testChangedSessionDiscardsInFlightLearningResponse() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        let client = makeClient()
        stubSections([42: section(42, date: "2026-10-23", weekIndex: nil)], beforeDetailResponse: {
            client.clearTokens()
        })

        do {
            try await ServerDataProvider.updateCurriculum(client: client, context: context)
            XCTFail("A former session must never commit its response")
        } catch is CancellationError {
        } catch {
            XCTFail("Expected cancellation after session change, got \(error)")
        }

        XCTAssertEqual(try context.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
    }

    @MainActor
    func testCancelledRefreshDoesNotChangeSnapshot() async throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        stubSections([42: section(42, date: "2026-10-23", weekIndex: nil)])
        let client = makeClient()
        let task = Task { @MainActor in
            try await ServerDataProvider.updateCurriculum(client: client, context: context)
        }
        task.cancel()
        do {
            try await task.value
            XCTFail("Cancelled refresh must not commit")
        } catch {}
        XCTAssertEqual(try context.fetch(FetchDescriptor<Course>()).map(\.name), ["Cached course"])
    }

    @MainActor
    func testClearLearningDataPreservesGradesFeedsAndBlackboard() throws {
        let context = try makeContext()
        try seedLearningSnapshot(context)
        try seedIndependentData(context)

        try ServerDataProvider.clearCachedLearningData(context: context)

        try assertNoLearningSnapshot(context)
        try assertIndependentDataRemains(context)
    }

    @MainActor
    private func assertNoLearningSnapshot(_ context: ModelContext, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<LocalLearningReceipt>()), 0, file: file, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Course>()), 0, file: file, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Lecture>()), 0, file: file, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Semester>()), 0, file: file, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Curriculum>()), 0, file: file, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Exam>()), 0, file: file, line: line)
    }

    @MainActor
    private func assertIndependentDataRemains(_ context: ModelContext, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Homework>()), 1, file: file, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ScoreEntry>()), 1, file: file, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ScoreSheet>()), 1, file: file, line: line)
        XCTAssertEqual(try context.fetch(FetchDescriptor<ScoreSheet>()).first?.entries.first?.score, "95", file: file, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Feed>()), 1, file: file, line: line)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FeedSource>()), 1, file: file, line: line)
    }

    @MainActor
    private func makeContext() throws -> ModelContext {
        let schema = SwiftDataStack.schema
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [configuration]))
        context.autosaveEnabled = false
        return context
    }

    private func makeClient() -> ServerClient {
        let tokenStore = MockTokenStore()
        tokenStore.accessToken = "fixture-access-token"
        return ServerClient(configuration: .init(baseURL: URL(string: "https://example.test")!,
                                                session: MockURLProtocol.mockSession(), tokenStore: tokenStore))
    }

    @MainActor
    private func seedLearningSnapshot(_ context: ModelContext) throws {
        let curriculum = Curriculum()
        context.insert(curriculum)
        let semester = Semester(jw_id: "old-term", name: "Cached term", startDate: date("2026-09-01T00:00:00Z"),
                                endDate: date("2027-01-31T00:00:00Z"))
        context.insert(semester)
        semester.curriculum = curriculum
        let course = Course(jw_id: 999, name: "Cached course", courseCode: "OLD", lessonCode: "OLD.01", teacherName: "Teacher")
        context.insert(course)
        course.semester = semester
        let lecture = Lecture(startDate: date("2026-10-23T00:00:00Z"), endDate: date("2026-10-23T01:00:00Z"),
                              name: "Cached lecture", location: "Old room", teacherName: "Teacher", periods: 1)
        context.insert(lecture)
        lecture.course = course
        context.insert(Exam(lessonCode: "OLD.01", courseName: "Cached exam", typeName: "Final",
                            startDate: date("2026-12-23T00:00:00Z"), endDate: date("2026-12-23T01:00:00Z"),
                            classRoomName: "Old room", classRoomBuildingName: "", classRoomDistrict: "", description: ""))
        try context.save()
    }

    @MainActor
    private func seedIndependentData(_ context: ModelContext) throws {
        context.insert(Homework(title: "Blackboard", courseName: "Private course", dueDate: date("2026-11-01T00:00:00Z")))
        let sheet = ScoreSheet(gpa: 4)
        context.insert(sheet)
        let grade = ScoreEntry(courseName: "Grade", courseCode: "G1", lessonCode: "G1.1", semesterID: "1",
                               semesterName: "Term", credit: 4, score: "95")
        context.insert(grade)
        grade.scoreSheet = sheet
        let source = FeedSource(url: URL(string: "https://example.test/feed")!, name: "News")
        context.insert(source)
        let feed = Feed(title: "Saved article", keywords: [], datePosted: date("2026-10-23T00:00:00Z"),
                        url: URL(string: "https://example.test/article")!)
        context.insert(feed)
        feed.source = source
        try context.save()
    }

    private enum ExamPageProblem: CaseIterable {
        case incomplete, duplicate, changedTotal, incorrectPages, unexpectedSection, unexpectedJWID, unavailable
        case differentRetiredID, differentRetiredJWID, repeatedHistoricalExam

        var affectsHistory: Bool {
            [.differentRetiredID, .differentRetiredJWID, .repeatedHistoricalExam].contains(self)
        }
    }

    private func stubExamPages(
        total: Int, retired: Bool = false, problem: ExamPageProblem? = nil, onLastPage: (() -> Void)? = nil
    ) {
        MockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            var status = 200
            let body: [String: Any]
            switch url.path {
            case "/api/workspace/subscriptions/current":
                var sections: [[String: Any]] = (1...20).map { id in
                    ["id": id + 100, "jwId": id, "code": "MATH.\(id)", "kind": "regular", "retiredAt": NSNull()]
                }
                if retired {
                    sections.append(["id": 1099, "jwId": 999, "code": "MATH.999", "kind": "regular",
                                     "retiredAt": "2026-10-30T00:00:00+08:00"])
                }
                body = ["subscription": ["userId": "fixture-student", "sections": sections]]
            case "/api/workspace/exams":
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
                XCTAssertEqual(value("pageSize"), "100")
                XCTAssertEqual(value("includeDateUnknown"), "false")
                let page = try XCTUnwrap(value("page").flatMap(Int.init))
                let offset = (page - 1) * 100
                var rows = (offset..<min(offset + 100, total)).map { self.workspaceExam($0 + 1) }
                var count = total
                var pages = max(1, (total + 99) / 100)
                if page == 2 {
                    onLastPage?()
                    switch problem {
                    case .incomplete: rows = []
                    case .duplicate: rows = [self.workspaceExam(1)]
                    case .changedTotal: count += 1
                    case .incorrectPages: pages = 1
                    case .unexpectedSection: rows[0]["sectionId"] = 333
                    case .unexpectedJWID:
                        var section = try XCTUnwrap(rows[0]["section"] as? [String: Any])
                        section["jwId"] = 0
                        rows[0]["section"] = section
                    case .unavailable: status = 503
                    case .differentRetiredID, .differentRetiredJWID, .repeatedHistoricalExam, nil: break
                    }
                }
                body = ["data": rows, "pagination": ["page": page, "pageSize": 100,
                        "total": count, "totalPages": pages]]
            case "/api/catalog/sections/999":
                var detail = self.section(999, date: "2026-10-23", weekIndex: nil)
                detail["retiredAt"] = "2026-10-30T00:00:00+08:00"
                if problem == .differentRetiredID { detail["id"] = 333 }
                if problem == .differentRetiredJWID { detail["jwId"] = 333 }
                let examID = problem == .repeatedHistoricalExam ? 1 : 999
                detail["exams"] = [["id": examID, "examDate": "2026-10-24"]]
                body = detail
            default:
                status = 404
                body = ["error": "Unexpected request"]
            }
            return (HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                    headerFields: ["Content-Type": "application/json"])!,
                    try JSONSerialization.data(withJSONObject: body))
        }
    }

    private func workspaceExam(_ id: Int) -> [String: Any] {
        let jwID = (id - 1) % 20 + 1
        var row: [String: Any] = [
            "id": id, "jwId": id + 1000, "sectionId": jwID + 100,
            "examDate": "2027-01-08T00:00:00+08:00", "startTime": 2300,
            "examBatch": ["id": 1, "nameCn": "Final"], "examMode": "Written",
            "examRooms": [["id": id, "room": " A\(id + 100) "]],
            "section": ["id": jwID + 100, "jwId": jwID, "code": "MATH.\(jwID)", "courseId": 11,
                        "course": ["id": 11, "jwId": 1001, "code": "MATH", "nameCn": "Calculus"]],
        ]
        if id != 101 { row["endTime"] = 100 }
        return row
    }

    private func stubSections(_ sections: [Int: [String: Any]], failingSection: Int? = nil,
                              beforeDetailResponse: (() -> Void)? = nil) {
        MockURLProtocol.requestHandler = { request in
            let object: Any
            var status = 200
            if request.url?.path == "/api/workspace/subscriptions/current" {
                object = ["subscription": ["userId": "fixture-student", "sections": sections.keys.sorted().map {
                    ["id": $0 + 100, "jwId": $0, "code": "MATH.\($0)", "kind": "regular"] as [String: Any]
                }]]
            } else if let key = Int(request.url?.lastPathComponent ?? ""), let section = sections[key] {
                beforeDetailResponse?()
                if key == failingSection {
                    status = 503
                    object = ["error": "Detail temporarily unavailable"]
                } else {
                    object = section
                }
            } else {
                status = 404
                object = ["error": "Unexpected fixture request"]
            }
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil,
                                    headerFields: ["Content-Type": "application/json"])!,
                    try JSONSerialization.data(withJSONObject: object))
        }
    }

    private func section(_ jwID: Int, semesterID: Int = 1, date: String, weekIndex: Int?) -> [String: Any] {
        [
            "id": jwID + 100, "jwId": jwID, "code": "MATH.\(jwID)", "credits": 4,
            "course": ["id": 11, "jwId": 1001, "code": "MATH", "nameCn": "Calculus"],
            "semester": ["id": semesterID, "jwId": semesterID + 100, "code": "TERM-\(semesterID)",
                         "nameCn": "Term \(semesterID)", "startDate": "2026-09-07T00:00:00+08:00",
                         "endDate": "2027-01-31T00:00:00+08:00"],
            "teachers": [], "exams": [],
            "schedules": [["id": jwID + 200, "date": date, "weekIndex": weekIndex as Any? ?? NSNull(),
                           "weekday": 1, "startTime": "08:15", "endTime": "09:45", "periods": 1.5,
                           "customPlace": "East 2201"]],
        ]
    }

    private func date(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }
}
