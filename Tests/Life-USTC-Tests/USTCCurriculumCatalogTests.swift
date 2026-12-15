import Dispatch
import LifeClientCore
import SwiftData
import XCTest
@testable import Life_USTC

final class USTCCurriculumCatalogTests: XCTestCase {
    private let suite = "CurriculumCatalog.\(UUID().uuidString)"
    private var preferences: UserDefaults { UserDefaults(suiteName: suite)! }
    private let catalogURL = URL(string: "https://catalog.example.test")!
    private let term = """
        {"id":16579,"jwId":461,"code":"20261","nameCn":"2026年秋季学期",
         "startDate":"2026-08-29T16:00:00.000Z","endDate":"2027-01-15T08:00:00+08:00"}
        """
    private let index = """
        {"semesterJwId":461,"sections":[
          {"jwId":49,"code":"PHYS.01","course":{"code":"PHYS","nameCn":"Physics"},"teachers":[]},
          {"jwId":58,"code":"MATH.02","course":{"code":"ALG","nameCn":"Algebra"},"teachers":[{"nameCn":"Chen"}]}
        ]}
        """
    private let enrollment = Data(#"{"d":{"lists":[{"course_name":"Sample(MATH.02)"},{"course_name":"Empty()"}]}}"#.utf8)
    private var catalog: USTCCurriculumCatalog {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        config.httpAdditionalHeaders = ["Authorization": "Bearer unused", "Cookie": "unused=value"]
        return USTCCurriculumCatalog(baseURL: catalogURL, configuration: config)
    }

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        preferences.removePersistentDomain(forName: suite)
        for request in MockURLProtocol.capturedRequests where request.url?.host == catalogURL.host {
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertNil(request.httpBody)
            XCTAssertFalse(request.httpShouldHandleCookies)
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        }
        MockURLProtocol.reset()
        super.tearDown()
    }

    func testPublicTermsUseSchoolIDsAndValidateEveryPage() async throws {
        let rows = (1...101).map { term.replacingOccurrences(of: "461", with: String($0)) }
        MockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            let page = try XCTUnwrap(items.first { $0.name == "page" }?.value)
            XCTAssertEqual(url.path, "/api/catalog/semesters")
            XCTAssertEqual(items.first { $0.name == "pageSize" }?.value, "100")
            let contents = page == "1" ? rows.prefix(100) : rows.suffix(1)
            let result = """
                {"data":[\(contents.joined(separator: ","))],
                 "pagination":{"page":\(page),"pageSize":100,"total":101,"totalPages":2}}
                """
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(result.utf8))
        }

        let result = try await catalog.terms()
        XCTAssertEqual(result.map(\.id), Array(1...101))
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)
        let first = try XCTUnwrap(result.first)
        XCTAssertEqual(ProductCalendar.dateTimeLabel(for: first.startDate), "2026-08-30 00:00")
        XCTAssertEqual(ProductCalendar.dateTimeLabel(for: first.endDate), "2027-01-15 08:00")
        XCTAssertTrue(first.contains(try XCTUnwrap(ProductCalendar.date(from: "2027-01-15T23:59:59+08:00"))))
        XCTAssertFalse(first.contains(try XCTUnwrap(ProductCalendar.date(from: "2027-01-16"))))
    }

    func testExtraChoicesOnlyChangeTheSelectedTermAndKeepOrder() {
        XCTAssertEqual(AdditionalCourseSelection.key, "USTCAdditionalCourseIDList")
        var selections = ["461": [58, 49, 58], "441": [58]]
        AdditionalCourseSelection.toggle(58, in: 461, selections: &selections)
        XCTAssertEqual(selections, ["461": [49], "441": [58]])
        AdditionalCourseSelection.toggle(58, in: 461, selections: &selections)
        XCTAssertEqual(selections, ["461": [49, 58], "441": [58]])
    }

    func testIncompleteSemesterReadCannotStartAnImport() async {
        let invalid = [
            (term, 2), (term + "," + term, 2), ("", 0),
            (term.replacingOccurrences(of: "2027-01", with: "2025-01"), 1),
            (term.replacingOccurrences(of: "461", with: "2147483648"), 1),
        ]
        for (rows, total) in invalid {
            let result = """
                {"data":[\(rows)],"pagination":{"page":1,"pageSize":100,"total":\(total),"totalPages":1}}
                """
            MockURLProtocol.stubData(Data(result.utf8))
            do {
                _ = try await catalog.terms()
                XCTFail("Accepted an incomplete semester list")
            } catch {}
        }
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, invalid.count)
    }

    func testSectionSearchIncludesTeacherAndBothSchoolCodes() async throws {
        MockURLProtocol.stubData(Data(index.utf8))
        let rows = try await catalog.sectionIndex(semesterID: 461).sections
        XCTAssertEqual(rows.map(\.jwId), [49, 58])
        for query in ["algebra", "chen", "MATH.02", "ALG"] {
            XCTAssertEqual(rows.filter { $0.matches(query) }.map(\.jwId), [58])
        }
        XCTAssertEqual(rows.filter { $0.matches("") }.count, 2)
        XCTAssertTrue(rows.filter { $0.matches("Not listed") }.isEmpty)
        MockURLProtocol.stubData(Data(#"{"semesterJwId":461,"sections":[]}"#.utf8))
        let empty = try await catalog.sectionIndex(semesterID: 461)
        XCTAssertTrue(empty.sections.isEmpty)
    }

    func testIndexRejectsWrongTermDuplicateOrMissingCodeAndNonSuccess() async {
        let rejected = [
            (index.replacingOccurrences(of: "461", with: "462"), 200),
            (index.replacingOccurrences(of: "58", with: "49"), 200),
            (index.replacingOccurrences(of: "PHYS.01", with: " "), 200),
            (index.replacingOccurrences(of: "58", with: "2147483648"), 200),
            (index, 206), (index, 401), (index, 503),
        ]
        for (body, status) in rejected {
            MockURLProtocol.stubData(Data(body.utf8), statusCode: status)
            do {
                _ = try await catalog.sectionIndex(semesterID: 461)
                XCTFail("Accepted an invalid public index")
            } catch {}
        }
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, rejected.count)
    }

    @MainActor
    func testGraduateCodesStayOnDeviceAndEmptyAliasDoesNotMatchEveryRow() async throws {
        MockURLProtocol.stubData(Data(index.utf8))
        let result = try await catalog.graduateEnrollment(semesterID: 461, enrollment: {
            XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)
            return self.enrollment
        }, validate: {})
        XCTAssertEqual(result.ids, [58])
        XCTAssertFalse(result.isComplete)
        XCTAssertEqual(MockURLProtocol.capturedRequests.compactMap { $0.url?.absoluteString }, [
            "https://catalog.example.test/api/catalog/semesters/461/section-index",
        ])
    }

    @MainActor
    func testGraduateCompletenessOnlyConsidersMatchingCodes() async throws {
        let thirdSection = #",{"jwId":59,"code":"PHYS.01","course":{"code":"PHYS","nameCn":"Physics"},"teachers":[]}"#
        XCTAssertTrue(index.hasSuffix("]}"))
        let duplicate = String(index.dropLast(2)) + thirdSection + "]}"
        let enrollment = Data(#"{"d":{"lists":[{"course_name":"Algebra(MATH.02)"}]}}"#.utf8)
        func match(_ body: String, _ rows: Data) async throws -> USTCCurriculumEnrollment {
            MockURLProtocol.stubData(Data(body.utf8))
            return try await catalog.graduateEnrollment(semesterID: 461, enrollment: { rows }, validate: {})
        }
        let unrelated = try await match(duplicate, enrollment)
        XCTAssertEqual(unrelated.ids, [58])
        XCTAssertTrue(unrelated.isComplete)

        let ambiguousIndex = duplicate.replacingOccurrences(of: "PHYS.01", with: "MATH.02")
        let masked = Data(#"{"d":{"lists":[{"course_name":"Algebra(MATH.02)"},{"course_name":"Physics(MISSING)"},{"course_name":"Unknown(OTHER)"}]}}"#.utf8)
        let ambiguous = try await match(ambiguousIndex, masked)
        XCTAssertEqual(ambiguous.ids, [49, 58, 59])
        XCTAssertFalse(ambiguous.isComplete)
    }

    @MainActor
    func testEmptyGraduateSelectionNeedsNoPublicCourseList() async throws {
        let result = try await catalog.graduateEnrollment(semesterID: 461, enrollment: {
            Data(#"{"d":{"lists":[]}}"#.utf8)
        }, validate: {})
        XCTAssertEqual(result.ids, [])
        XCTAssertTrue(result.isComplete)
        XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)
    }

    @MainActor
    func testMalformedOrSupersededGraduateResponseStopsBeforeCatalogRead() async {
        for source in [
            "{", #"{"error":"retry"}"#, #"{"d":{"lists":[{}]}}"#,
            #"{"error":"retry","d":{"lists":[]}}"#, #"{"d":{"error":"retry","lists":[]}}"#,
        ] {
            do {
                _ = try await catalog.graduateEnrollment(semesterID: 461, enrollment: {
                    Data(source.utf8)
                }, validate: {})
                XCTFail("Malformed enrollment must stop before public matching")
            } catch {}
        }
        var current = true
        do {
            _ = try await catalog.graduateEnrollment(semesterID: 461, enrollment: {
                current = false
                return self.enrollment
            }, validate: {
                if !current { throw CancellationError() }
            })
            XCTFail("A changed account must cancel matching")
        } catch is CancellationError {} catch { XCTFail("Unexpected error \(error)") }
        XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)
    }

    private var detail: String {
        """
        {"id":21,"jwId":58,"code":"MATH.02","credits":2,
         "course":{"id":201,"jwId":301,"code":"ALG","nameCn":"Algebra"},
         "teachers":[{"id":3,"nameCn":"Chen"}],"semester":\(term),
         "dateTimePlacePersonText":["Friday","Room 1"],
         "schedules":[{"id":7,"date":"2026-09-03T16:00:00Z","weekday":5,"periods":3,
             "startTime":"09:45","endTime":"12:10","startUnit":3,"endUnit":5,
             "customPlace":" ","room":{"id":82,"namePrimary":"Room 1"}}]}
        """
    }

    func testSectionDetailConvertsTimesLocationsAndSlotsBeforeWriting() async throws {
        MockURLProtocol.stubData(Data(detail.utf8))
        let course = try await catalog.fetchCourse(semesterId: "461", courseId: 58)
        XCTAssertEqual(MockURLProtocol.capturedRequests.first?.url?.path, "/api/catalog/sections/58")
        XCTAssertEqual(course.id, 58)
        XCTAssertEqual(course.courseCode, "ALG")
        XCTAssertEqual(course.lessonCode, "MATH.02")
        XCTAssertEqual(course.teacherName, "Chen")
        XCTAssertEqual(course.dateTimePlacePersonText, "Friday\nRoom 1")
        XCTAssertEqual(course.lectures.count, 1)
        let meeting = try XCTUnwrap(course.lectures.first)
        XCTAssertEqual(meeting.name, "Algebra")
        XCTAssertEqual(meeting.location, "Room 1")
        XCTAssertEqual(meeting.startIndex, 3)
        XCTAssertEqual(meeting.endIndex, 5)
        XCTAssertEqual(ProductCalendar.dateTimeLabel(for: Date(timeIntervalSince1970: meeting.startDate)), "2026-09-04 09:45")
        XCTAssertEqual(ProductCalendar.dateTimeLabel(for: Date(timeIntervalSince1970: meeting.endDate)), "2026-09-04 12:10")
    }

    func testMismatchedSectionOrBrokenMeetingCannotReplaceStoredLectures() async {
        let cases = [
            ("461", "462"), ("58", "59"), ("09:45", "09:78"), ("schedules", "unavailable"),
            ("2026-09-03", "2026-09-31"),
        ]
        for (field, changed) in cases {
            MockURLProtocol.stubData(Data(detail.replacingOccurrences(of: field, with: changed).utf8))
            do {
                _ = try await catalog.fetchCourse(semesterId: "461", courseId: 58)
                XCTFail("Expected invalid \(field) to stop the update")
            } catch {}
        }
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, cases.count)
    }

    func testUndatedMeetingsUseBoundedTeachingWeekOrRemainUnscheduled() async throws {
        for week in [1, 0, 999] {
            let body = detail.replacingOccurrences(of: #""2026-09-03T16:00:00Z""#, with: "null,\"weekIndex\":\(week)")
            MockURLProtocol.stubData(Data(body.utf8))
            let course = try await catalog.fetchCourse(semesterId: "461", courseId: 58)
            let starts = course.lectures.map { ProductCalendar.dateTimeLabel(for: Date(timeIntervalSince1970: $0.startDate)) }
            XCTAssertEqual(starts, week == 1 ? ["2026-09-04 09:45"] : [])
        }
    }

    func testAASConfirmationRequiresPositiveIDsAndWellFormedAuthoritativeArrays() {
        for body in [
            #"{}"#, #"{"lessonIds":null}"#, #"{"lessonIds":[0]}"#, #"{"lessonIds":[-1]}"#,
            #"{"lessonIds":[true]}"#, #"{"lessonIds":[2147483648]}"#, #"{"lessonIds":[],"error":"retry"}"#,
            #"{"studentTableVm":{"lessonIds":[]},"lessonIds":"malformed"}"#,
            #"{"studentTableVm":{"lessonIds":null},"lessonIds":[]}"#,
            #"{"studentTableVm":{"lessonIds":[false]},"lessonIds":[]}"#,
            #"{"studentTableVm":{"error":"retry","lessonIds":[]},"lessonIds":[]}"#,
        ] {
            for ids in [[], [0], [1], [-1], [2147483648]] {
                XCTAssertFalse(USTCAASService.confirms(ids, in: Data(body.utf8)), body)
            }
        }
        XCTAssertTrue(USTCAASService.confirms([], in: Data(#"{"lessonIds":[]}"#.utf8)))
        let body = Data(#"{"studentTableVm":{"lessonIds":[8,7,7]},"lessonIds":[9]}"#.utf8)
        XCTAssertTrue(USTCAASService.confirms([7, 8], in: body))
        XCTAssertFalse(USTCAASService.confirms([9], in: body))
    }
}

// MARK: - Local timetable import

extension USTCCurriculumCatalogTests {
    private var importDate: Date { ProductCalendar.date(from: "2026-09-04")! }

    private var paths: [String] {
        MockURLProtocol.capturedRequests.compactMap { $0.url?.path }
    }

    @MainActor
    private func importFixture() throws -> (USTCCurriculumRefresh, ModelContainer) {
        let schema = SwiftDataStack.schema
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let store = try ModelContainer(for: schema, configurations: [configuration])
        let refresh = USTCCurriculumRefresh(
            catalog: catalog, schoolSession: MockURLProtocol.mockSession(), preferences: preferences
        )
        return (refresh, store)
    }

    private func stubImport(
        secondCourseStatus: Int = 200, otherTableStatus: Int = 200, includeFuture: Bool = false,
        currentTable: String = #"{"lessonIds":[58]}"#,
        graduate: Data = Data(#"{"d":{"lists":[{"course_name":"Sample(MATH.02)"}]}}"#.utf8),
        location: String = "Room 1"
    ) {
        let earlier = term.replacingOccurrences(of: "461", with: "441")
            .replacingOccurrences(of: "2026-", with: "2025-")
            .replacingOccurrences(of: "2027-", with: "2026-")
        let future = term.replacingOccurrences(of: "461", with: "481")
            .replacingOccurrences(of: "2027-", with: "2028-")
            .replacingOccurrences(of: "2026-", with: "2027-")
        let rows = includeFuture ? [future, term, earlier] : [term, earlier]
        let semesters = """
            {"data":[\(rows.joined(separator: ","))],
             "pagination":{"page":1,"pageSize":100,"total":\(rows.count),"totalPages":1}}
            """
        let first = detail.replacingOccurrences(of: "Room 1", with: location)
        let second = first.replacingOccurrences(of: "58", with: "49")
            .replacingOccurrences(of: "Algebra", with: "Physics")
            .replacingOccurrences(of: "MATH.02", with: "PHYS.01")
        MockURLProtocol.requestHandler = { [index] request in
            let url = try XCTUnwrap(request.url)
            func respond(_ data: Data, status: Int = 200, finalURL: URL? = nil) -> (HTTPURLResponse, Data) {
                (HTTPURLResponse(url: finalURL ?? url, statusCode: status, httpVersion: nil, headerFields: nil)!, data)
            }
            switch url.path {
            case "/api/catalog/semesters":
                return respond(Data(semesters.utf8))
            case "/for-std/course-table":
                return respond(Data(), finalURL: URL(string: "https://jw.ustc.edu.cn/for-std/course-table/info/0012345"))
            case "/for-std/course-table/get-data":
                if url.query?.contains("semesterId=461") == true { return respond(Data(currentTable.utf8)) }
                return respond(Data(#"{"lessonIds":[]}"#.utf8), status: otherTableStatus)
            case "/a_ustc/api/cas/index", "/cas/login":
                return respond(Data("OK".utf8))
            case "/xkjg/wap/default/get-index":
                return respond(graduate)
            case "/api/catalog/semesters/461/section-index":
                return respond(Data(index.utf8))
            case "/api/catalog/sections/58":
                return respond(Data(first.utf8))
            case "/api/catalog/sections/49":
                return respond(Data(second.utf8), status: secondCourseStatus)
            default:
                throw URLError(.badURL)
            }
        }
    }

    @MainActor
    func testSemesterFailureStopsBeforeUniversitySignIn() async throws {
        let (refresh, store) = try importFixture()
        MockURLProtocol.stubData(Data("not found".utf8), statusCode: 404)
        do {
            try await refresh.run(in: store, studentType: .graduate, additional: [:], isCurrent: { true }) {
                XCTFail("A failed public read must not start a university login")
                return false
            }
            XCTFail("HTTP 404 must surface as an import failure")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .badServerResponse)
        }
        XCTAssertEqual(paths, ["/api/catalog/semesters"])
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<Semester>()), 0)
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<LocalLearningReceipt>()), 0)
    }

    @MainActor
    func testOneUndergraduateLoginAndStudentLookupAcrossSemestersAndExtraCourses() async throws {
        let (refresh, store) = try importFixture()
        stubImport()
        var logins = 0
        try await refresh.run(in: store, studentType: .undergraduate, additional: ["461": [58, 49, 49]],
                              at: importDate, isCurrent: { true }) {
            XCTAssertEqual(self.paths, ["/api/catalog/semesters"])
            logins += 1
            return true
        }
        XCTAssertEqual(logins, 1)
        XCTAssertEqual(paths, [
            "/api/catalog/semesters", "/for-std/course-table", "/for-std/course-table/get-data",
            "/api/catalog/sections/58", "/api/catalog/sections/49", "/for-std/course-table/get-data",
        ])
        let reads = MockURLProtocol.capturedRequests.compactMap { $0.url }.filter { $0.path.hasSuffix("/get-data") }
        XCTAssertEqual(reads.map(\.absoluteString), [461, 441].map {
            "https://jw.ustc.edu.cn/for-std/course-table/get-data?bizTypeId=2&semesterId=\($0)&dataId=0012345"
        })
        let reader = ModelContext(store)
        let session = try XCTUnwrap(USTCLearningSession.current(in: preferences))
        XCTAssertTrue(try ServerDataProvider.canReuseOnLaunch(signedIn: false, localSession: session, context: reader))
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Semester>()), 2)
        XCTAssertEqual(try reader.fetch(FetchDescriptor<Course>()).map(\.jw_id).sorted(), [49, 58])
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<Lecture>()), 2)
        for course in try reader.fetch(FetchDescriptor<Course>()) {
            XCTAssertEqual(course.lectures.count, 1)
            XCTAssertTrue(course.lectures.first?.course === course)
        }
    }

    @MainActor
    func testUndergraduateImportKeepsLastGoodTimetableWhenAnotherTermFails() async throws {
        let (refresh, store) = try importFixture()
        let start = try XCTUnwrap(ProductCalendar.date(from: "2026-08-29T16:00:00Z"))
        func run() async throws {
            try await refresh.run(in: store, studentType: .undergraduate, additional: [:],
                                  at: start, isCurrent: { true }) { true }
        }
        func termIDs() -> [String] {
            MockURLProtocol.capturedRequests.compactMap { request in
                guard let url = request.url, url.path.hasSuffix("/get-data") else { return nil }
                return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                    .first { $0.name == "semesterId" }?.value
            }
        }

        stubImport()
        try await run()
        MockURLProtocol.reset()
        stubImport(otherTableStatus: 503, includeFuture: true, location: "New room")
        do {
            try await run()
            XCTFail("A failed future term must remain retryable")
        } catch {
            XCTAssertFalse(error is CancellationError)
        }
        XCTAssertEqual(termIDs(), ["461", "481"])
        XCTAssertEqual(try storedIDs(store), [58])
        XCTAssertEqual(try storedRooms(store), ["Room 1"])
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<Semester>()), 2)

        MockURLProtocol.reset()
        stubImport(includeFuture: true, location: "New room")
        try await run()
        XCTAssertEqual(termIDs(), ["461", "481", "441"])
        XCTAssertEqual(try storedIDs(store), [58])
        XCTAssertEqual(try storedRooms(store), ["New room"])
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<Semester>()), 3)
    }

    @MainActor
    func testGraduateImportUsesOnlyTheActiveTermAndMatchesBeforeReadingDetails() async throws {
        let (refresh, store) = try importFixture()
        stubImport()
        try await refresh.run(in: store, studentType: .graduate, additional: ["441": [49]],
                              at: importDate, isCurrent: { true }) {
            XCTAssertEqual(self.paths, ["/api/catalog/semesters"])
            return true
        }
        XCTAssertEqual(paths, [
            "/api/catalog/semesters", "/a_ustc/api/cas/index", "/cas/login", "/xkjg/wap/default/get-index",
            "/api/catalog/semesters/461/section-index", "/api/catalog/sections/58",
        ])
        let reader = ModelContext(store)
        let course = try XCTUnwrap(reader.fetch(FetchDescriptor<Course>()).first)
        XCTAssertEqual(course.jw_id, 58)
        XCTAssertEqual(course.semester?.jw_id, "461")
        XCTAssertEqual(course.lectures.first?.location, "Room 1")

        MockURLProtocol.reset()
        stubImport()
        try await refresh.run(in: store, studentType: .graduate, additional: [:],
                              at: .distantPast, isCurrent: { true }) {
            XCTFail("No current semester requires no school session")
            return false
        }
        XCTAssertEqual(paths, ["/api/catalog/semesters"])
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<Semester>()), 2)
    }

    @MainActor
    func testGraduateTermsBeforeLoginAllowTheFirstPrivateImportToPersist() async throws {
        let (refresh, store) = try importFixture()
        stubImport()
        try await refresh.run(in: store, studentType: .graduate, additional: [:],
                              at: .distantPast, isCurrent: { true }) {
            XCTFail("Only public semester dates should be read")
            return false
        }
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<Semester>()), 2)
        XCTAssertNil(USTCLearningSession.current(in: preferences))
        stubImport()
        try await refresh.run(in: store, studentType: .graduate, additional: [:],
                              at: importDate, isCurrent: { true }, authenticate: { true })
        let reader = ModelContext(store)
        let session = try XCTUnwrap(USTCLearningSession.current(in: preferences))
        XCTAssertTrue(try ServerDataProvider.canReuseOnLaunch(signedIn: false, localSession: session, context: reader))
        XCTAssertEqual(try reader.fetch(FetchDescriptor<Course>()).map(\.jw_id), [58])
    }

    @MainActor
    func testAccountChangesStopEnrollmentAndBlockLateCourseWrites() async throws {
        let (refresh, store) = try importFixture()
        stubImport()
        do {
            try await refresh.run(in: store, studentType: .undergraduate, additional: [:], isCurrent: { true }) {
                refresh.invalidate()
                return true
            }
            XCTFail("A replaced university sign-in cannot start enrollment reads")
        } catch is CancellationError {}
        XCTAssertEqual(paths, ["/api/catalog/semesters"])
        do {
            try await refresh.run(in: store, studentType: .undergraduate, additional: ["461": [49]],
                                  isCurrent: { self.paths.last != "/api/catalog/sections/49" }) { true }
            XCTFail("A new account cannot inherit a partially read timetable")
        } catch is CancellationError {}
        XCTAssertEqual(paths.suffix(2), ["/api/catalog/sections/58", "/api/catalog/sections/49"])
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<Course>()), 0)
    }

    @MainActor
    func testSecondCourseReadFailureKeepsBothPreviousCoursesAndAllowsRetry() async throws {
        let (refresh, store) = try importFixture()
        func run() async throws {
            try await refresh.run(in: store, studentType: .undergraduate, additional: ["461": [49]],
                                  at: importDate, isCurrent: { true }) { true }
        }
        stubImport()
        try await run()
        XCTAssertEqual(try storedRooms(store), ["Room 1", "Room 1"])

        MockURLProtocol.reset()
        stubImport(secondCourseStatus: 503, location: "New room")
        do {
            try await run()
            XCTFail("A rejected course must leave the previous timetable intact")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .badServerResponse)
        }
        XCTAssertEqual(paths.suffix(2), ["/api/catalog/sections/58", "/api/catalog/sections/49"])
        XCTAssertEqual(try storedIDs(store), [49, 58])
        XCTAssertEqual(try storedRooms(store), ["Room 1", "Room 1"])

        MockURLProtocol.reset()
        stubImport(location: "New room")
        try await run()
        XCTAssertEqual(try storedIDs(store), [49, 58])
        XCTAssertEqual(try storedRooms(store), ["New room", "New room"])
    }

    @MainActor
    func testRejectedTimetableSaveRollsBackBothCoursesAndAllowsRetry() async throws {
        enum PersistenceFailure: Error { case rejected }
        let (refresh, store) = try importFixture()
        func run() async throws {
            try await refresh.run(in: store, studentType: .undergraduate, additional: ["461": [49]],
                                  at: importDate, isCurrent: { true }) { true }
        }
        stubImport()
        try await run()
        stubImport(location: "New room")
        var saves = 0
        do {
            try await refresh.run(in: store, studentType: .undergraduate, additional: ["461": [49]],
                                  at: importDate, isCurrent: { true }, save: { writer in
                saves += 1
                XCTAssertFalse(writer.autosaveEnabled)
                let lectures = try writer.fetch(FetchDescriptor<Lecture>())
                XCTAssertEqual(lectures.map(\.location).sorted(), ["New room", "New room"])
                XCTAssertEqual(try self.storedRooms(store), ["Room 1", "Room 1"])
                throw PersistenceFailure.rejected
            }) { true }
            XCTFail("The importer must surface the failed save")
        } catch PersistenceFailure.rejected {}
        XCTAssertEqual(saves, 1)
        XCTAssertEqual(try storedIDs(store), [49, 58])
        XCTAssertEqual(try storedRooms(store), ["Room 1", "Room 1"])

        try await run()
        XCTAssertEqual(try storedIDs(store), [49, 58])
        XCTAssertEqual(try storedRooms(store), ["New room", "New room"])
    }

    @MainActor
    func testExamImportDuringTimetableReadKeepsOneSessionReceipt() async throws {
        let (refresh, store) = try importFixture()
        stubImport()
        let courseRequested = expectation(description: "The timetable is waiting for its second course")
        let releaseCourse = DispatchSemaphore(value: 0)
        let respond = try XCTUnwrap(MockURLProtocol.requestHandler)
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/sections/49" {
                courseRequested.fulfill()
                guard releaseCourse.wait(timeout: .now() + 10) == .success else {
                    throw URLError(.timedOut)
                }
            }
            return try respond(request)
        }
        let timetable = Task {
            try await refresh.run(in: store, studentType: .undergraduate, additional: ["461": [49]],
                                  at: importDate, isCurrent: { true }) { true }
        }
        defer {
            releaseCourse.signal()
            timetable.cancel()
        }
        await fulfillment(of: [courseRequested], timeout: 5)
        XCTAssertEqual(try storedIDs(store), [])

        let rows = try USTCAcademic.parseExams(Data("""
        <table id="exams"><tbody>
        <tr><td>MATH.02</td><td>Final</td><td>Algebra</td><td>2027-01-08 09:00-10:00</td>
            <td>2201</td><td>Building 2</td><td>East</td><td>Bring ID</td></tr>
        </tbody></table>
        """.utf8))
        try await USTCExamRefresh(preferences: preferences).run(
            in: store, isCurrent: { true }, authenticate: { true }, fetch: { rows }
        )
        let examReader = ModelContext(store)
        let receipt = try XCTUnwrap(examReader.fetch(FetchDescriptor<LocalLearningReceipt>()).first)
        let session = try XCTUnwrap(USTCLearningSession.current(in: preferences))
        XCTAssertEqual(receipt.session, session)

        releaseCourse.signal()
        try await timetable.value
        let reader = ModelContext(store)
        XCTAssertEqual(try storedIDs(store), [49, 58])
        XCTAssertEqual(try reader.fetch(FetchDescriptor<Exam>()).map(\.courseName), ["Algebra"])
        XCTAssertEqual(try reader.fetch(FetchDescriptor<LocalLearningReceipt>()).map(\.persistentModelID),
                       [receipt.persistentModelID])
        XCTAssertTrue(try ServerDataProvider.canReuseOnLaunch(signedIn: false, localSession: session, context: reader))
    }

    @MainActor
    private func storedRooms(_ store: ModelContainer) throws -> [String] {
        try ModelContext(store).fetch(FetchDescriptor<Lecture>()).map(\.location).sorted()
    }

}

// MARK: - Removing a local extra course

extension USTCCurriculumCatalogTests {
    @MainActor
    private func importChoices(
        _ choices: [Int]?, into store: ModelContainer, as type: USTCStudentType = .undergraduate
    ) async throws {
        let refresh = USTCCurriculumRefresh(
            catalog: catalog, schoolSession: MockURLProtocol.mockSession(), preferences: preferences
        )
        let extra = choices.map { ["461": $0] } ?? [:]
        try await refresh.run(in: store, studentType: type, additional: extra, at: importDate, isCurrent: { true }) { true }
    }

    @MainActor
    private func storedIDs(_ store: ModelContainer) throws -> [Int] {
        try ModelContext(store).fetch(FetchDescriptor<Course>()).map(\.jw_id).sorted()
    }

    @MainActor
    func testOnlyAnExplicitDeselectionAfterCompleteRefreshRemovesAnExtraCourse() async throws {
        let (_, store) = try importFixture()
        stubImport()
        try await importChoices([49], into: store)
        try await importChoices(nil, into: store)
        XCTAssertEqual(try storedIDs(store), [49, 58])
        stubImport(currentTable: #"{"error":"incomplete"}"#)
        do {
            try await importChoices([], into: store)
            XCTFail("An incomplete enrollment response cannot be committed")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .cannotParseResponse)
        }
        XCTAssertEqual(try storedIDs(store), [49, 58])
        stubImport(otherTableStatus: 503)
        do {
            try await importChoices([], into: store)
            XCTFail("A later table failure must stop cleanup")
        } catch {}
        XCTAssertEqual(try storedIDs(store), [49, 58])
        stubImport()
        try await importChoices([], into: store)
        XCTAssertEqual(try storedIDs(store), [58])
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<Lecture>()), 1)
    }

    @MainActor
    func testEnrollmentAndNewAccountPreventDeletingAnOldExtra() async throws {
        for enrolled in [true, false] {
            let (_, store) = try importFixture()
            stubImport()
            try await importChoices([49], into: store)
            if enrolled {
                stubImport(currentTable: #"{"studentTableVm":{"lessonIds":[49,58]}}"#)
                try await importChoices([49], into: store)
                let reader = ModelContext(store)
                XCTAssertTrue(try reader.fetch(FetchDescriptor<Course>()).allSatisfy { $0.additionalInfo.isEmpty })
            } else {
                USTCLearningSession.invalidate(in: preferences)
                try await importChoices([49], into: store)
            }
            stubImport()
            try await importChoices([], into: store)
            XCTAssertEqual(try storedIDs(store), [49, 58])
            let reader = ModelContext(store)
            let session = try XCTUnwrap(USTCLearningSession.current(in: preferences))
            XCTAssertEqual(try ServerDataProvider.canReuseOnLaunch(
                signedIn: false, localSession: session, context: reader
            ), enrolled)
            XCTAssertFalse(try ServerDataProvider.canReuseOnLaunch(signedIn: true, localSession: nil, context: reader))
        }
    }

    @MainActor
    func testGraduateCleanupRequiresEveryEnrollmentToMatch() async throws {
        let (_, store) = try importFixture()
        let empty = Data(#"{"d":{"lists":[]}}"#.utf8)
        stubImport(graduate: empty)
        try await importChoices([49], into: store, as: .graduate)
        stubImport(graduate: enrollment)
        do {
            try await importChoices([], into: store, as: .graduate)
            XCTFail("A partial match cannot replace the previous local timetable")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .cannotParseResponse)
        }
        XCTAssertEqual(try storedIDs(store), [49])
        stubImport()
        try await importChoices([], into: store, as: .graduate)
        XCTAssertEqual(try storedIDs(store), [58])
    }

    @MainActor
    func testLegacyOrEditedExtraIsNeverAdoptedOrDeleted() async throws {
        for change in ["legacy", "course", "lecture", "metadata"] {
            let (_, store) = try importFixture()
            stubImport()
            try await importChoices([49], into: store)
            let editor = ModelContext(store)
            let course = try XCTUnwrap(editor.fetch(FetchDescriptor<Course>()).first { $0.jw_id == 49 })
            let meeting = try XCTUnwrap(course.lectures.first)
            switch change {
            case "legacy": course.additionalInfo = [:]
            case "course": course.name = "Edited"
            case "lecture": meeting.location = "Another room"
            default: meeting.additionalInfo["note"] = "Keep"
            }
            try editor.save()
            try await importChoices([49], into: store)
            try await importChoices([], into: store)
            let reader = ModelContext(store)
            let retained = try XCTUnwrap(reader.fetch(FetchDescriptor<Course>()).first { $0.jw_id == 49 })
            XCTAssertEqual(retained.name, course.name)
            XCTAssertEqual(retained.lectures.first?.location, meeting.location)
            XCTAssertEqual(retained.lectures.first?.additionalInfo, meeting.additionalInfo)
        }
    }

    @MainActor
    func testCleanupChecksStudentAndRollsBackARejectedDeletion() async throws {
        let (_, store) = try importFixture()
        stubImport()
        try await importChoices([49], into: store)
        let session = USTCLearningSession.forImport(in: preferences)
        let owner = USTCExtraCourseOwner(session: session, studentType: .undergraduate, studentID: "0012345")
        let other = USTCExtraCourseOwner(session: session, studentType: .undergraduate, studentID: "0099999")
        let writer = ModelContext(store)
        writer.autosaveEnabled = false
        let extra = try XCTUnwrap(writer.fetch(FetchDescriptor<Course>()).first { $0.jw_id == 49 })
        XCTAssertTrue(owner.owns(extra))
        XCTAssertFalse(other.owns(extra))
        let signature = try XCTUnwrap(extra.additionalInfo.values.first)
        XCTAssertEqual(Data(base64Encoded: signature)?.count, 32)
        XCTAssertThrowsError(try owner.removeDeselected(keeping: ["461": [58]], in: writer) { _ in
            throw CocoaError(.fileWriteOutOfSpace)
        })
        XCTAssertFalse(writer.hasChanges)
        XCTAssertEqual(try storedIDs(store), [49, 58])
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<Lecture>()), 2)
    }
}
