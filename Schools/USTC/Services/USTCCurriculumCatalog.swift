import Foundation
import LifeClientCore

protocol USTCCourseSource {
    func fetchCourse(semesterId: String, courseId: Int) async throws -> USTCStaticCourse
}

extension USTCStaticService: USTCCourseSource {}

struct USTCCurriculumEnrollment {
    let ids: [Int]
    /// Indicates that every enrollment record was matched before the import can commit.
    let isComplete: Bool
}

enum AdditionalCourseSelection {
    static let key = "USTCAdditionalCourseIDList"

    static func toggle(_ section: Int, in semester: Int, selections: inout [String: [Int]]) {
        let key = String(semester)
        var ids = selections[key] ?? []
        if ids.contains(section) {
            ids.removeAll { $0 == section }
        } else {
            ids.append(section)
        }
        selections[key] = ids
    }
}

/// Public catalog reads for the on-device university timetable. The school
/// session and the signed-in workspace client never participate in these GETs.
struct USTCCurriculumCatalog: USTCCourseSource {
    static let shared = USTCCurriculumCatalog()

    struct Term: Identifiable {
        let id: Int
        let name: String
        let startDate: Date
        let endDate: Date

        func contains(_ date: Date) -> Bool {
            let day = ProductCalendar.dayStart(date)
            return ProductCalendar.dayStart(startDate) <= day && day <= ProductCalendar.dayStart(endDate)
        }
    }

    struct SectionIndex: Decodable {
        struct Section: Decodable {
            struct Course: Decodable {
                let code: String
                let nameCn: String
            }
            struct Teacher: Decodable {
                let nameCn: String
            }
            let jwId: Int
            let code: String
            let course: Course
            let teachers: [Teacher]

            var name: String { course.nameCn.isEmpty ? code : course.nameCn }
            var teacherNames: String {
                teachers.map(\.nameCn).filter { !$0.isEmpty }.joined(separator: ", ")
            }

            func matches(_ query: String) -> Bool {
                query.isEmpty || [name, teacherNames, code, course.code].contains {
                    $0.localizedStandardContains(query)
                }
            }
        }

        let semesterJwId: Int
        let sections: [Section]

        func matchingIDs(for enrollment: USTCGraduateAppCourses) throws -> [Int] {
            // The old files had two spellings of the same school code. Supply
            // both so an empty university capture cannot match a missing alias.
            struct Match: Encodable {
                enum CodingKeys: String, CodingKey {
                    case id, lessonCode, legacyLessonCode = "lesson_code"
                }
                let id: Int
                let lessonCode: String
                let legacyLessonCode: String
            }
            let rows = sections.map { Match(id: $0.jwId, lessonCode: $0.code, legacyLessonCode: $0.code) }
            return try enrollment.matchCourseIDs(in: JSONEncoder().encode(rows))
        }
    }

    private let baseURL: URL
    private let session: URLSession

    init(
        baseURL: URL = ServerClientConfiguration.resolvedBaseURL,
        configuration: URLSessionConfiguration = .ephemeral
    ) {
        self.baseURL = baseURL
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.httpAdditionalHeaders = ["Accept": "application/json"]
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration)
    }

    private func read<T: Decodable>(_ endpoint: ServerEndpoint) async throws -> T {
        try Task.checkCancellation()
        var request = try endpoint.buildURLRequest(baseURL: baseURL)
        request.httpShouldHandleCookies = false
        let response = try await ClientCoreServer.send(request, session: session, followsRedirects: false)
        try Task.checkCancellation()
        guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try ServerClient.makeDecoder().decode(T.self, from: response.body)
    }

    func terms(validate: @MainActor () throws -> Void = {}) async throws -> [Term] {
        let size = 100
        var number = 1
        var total: Int?
        var ids = Set<Int>()
        var terms: [Term] = []
        while true {
            try await validate()
            let page: PaginatedResponse<ServerSemester> = try await read(.listSemesters(page: number, pageSize: size))
            let info = page.pagination
            guard info.page == number, info.pageSize == size, info.total > 0,
                  info.totalPages == (info.total - 1) / size + 1,
                  info.total == (total ?? info.total),
                  page.data.count == min(size, info.total - terms.count) else {
                throw URLError(.badServerResponse)
            }
            total = info.total
            for item in page.data {
                guard let id = item.jwId, id > 0, Int32(exactly: id) != nil, ids.insert(id).inserted,
                      let start = item.startDate, let end = item.endDate, start <= end else {
                    throw URLError(.badServerResponse)
                }
                terms.append(Term(id: id, name: item.nameCn, startDate: start, endDate: end))
            }
            if terms.count == info.total { return terms }
            number += 1
        }
    }

    func sectionIndex(semesterID: Int) async throws -> SectionIndex {
        guard semesterID > 0, Int32(exactly: semesterID) != nil else { throw URLError(.badURL) }
        let index: SectionIndex = try await read(.semesterSectionIndex(jwId: semesterID))
        guard index.semesterJwId == semesterID else { throw URLError(.badServerResponse) }
        var previous = 0
        for section in index.sections {
            guard section.jwId > previous, Int32(exactly: section.jwId) != nil,
                  !section.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw URLError(.badServerResponse)
            }
            previous = section.jwId
        }
        return index
    }

    @MainActor
    func graduateEnrollment(
        semesterID: Int,
        enrollment: () async throws -> Data,
        validate: @MainActor () throws -> Void
    ) async throws -> USTCCurriculumEnrollment {
        try validate()
        let data = try await enrollment()
        try validate()
        // The compatibility parser treats a missing lists field as an empty
        // result. An error object from the school is not a valid empty term.
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let payload = object?["d"] as? [String: Any]
        guard object?["error"] == nil, payload?["error"] == nil,
              let courses = payload?["lists"] as? [[String: Any]],
              courses.allSatisfy({ $0["course_name"] is String }) else {
            throw URLError(.cannotParseResponse)
        }
        if courses.isEmpty { return USTCCurriculumEnrollment(ids: [], isComplete: true) }
        let selection = try USTCStatic.parseGraduateAppCourses(data)
        let index = try await sectionIndex(semesterID: semesterID)
        try validate()
        let ids = try index.matchingIDs(for: selection)
        // Each enrollment row must refer to a distinct, unambiguous catalog section.
        let matchedIDs = Set(ids)
        let matchedCodes = Set(index.sections.lazy.filter { matchedIDs.contains($0.jwId) }.map(\.code))
        let complete = ids.count == courses.count && matchedCodes.count == ids.count
        return USTCCurriculumEnrollment(ids: ids, isComplete: complete)
    }

    func fetchCourse(semesterId: String, courseId: Int) async throws -> USTCStaticCourse {
        guard let term = Int(semesterId), term > 0, Int32(exactly: term) != nil,
              courseId > 0, Int32(exactly: courseId) != nil else { throw URLError(.badURL) }
        let section: ServerSectionDetail = try await read(.getSection(jwId: String(courseId)))
        guard section.jwId == courseId, section.semester?.jwId == term,
              let course = section.course, let meetings = section.schedules else {
            throw URLError(.badServerResponse)
        }
        let name = course.nameCn.isEmpty ? section.code : course.nameCn
        let teachers = section.teachers?.map(\.nameCn).filter { !$0.isEmpty }.joined(separator: ", ") ?? ""
        let lectures = try meetings.compactMap { schedule -> USTCStaticLecture? in
            let clock = schedule.clock
            // An undated placeholder without a usable teaching week has no
            // event to display. A malformed published day is a failed read.
            guard let day = ServerDataProvider.meetingDate(schedule, semester: section.semester) else {
                if schedule.date == nil { return nil }
                throw URLError(.badServerResponse)
            }
            guard let start = clock.startDate(on: day), let end = clock.endDate(on: day), start < end else {
                throw URLError(.badServerResponse)
            }
            return USTCStaticLecture(
                startDate: start.timeIntervalSince1970, endDate: end.timeIntervalSince1970, name: name,
                location: schedule.location ?? "", teacherName: teachers, periods: schedule.periods ?? 0,
                startIndex: schedule.startUnit, endIndex: schedule.endUnit
            )
        }
        return USTCStaticCourse(
            id: section.jwId, name: name, courseCode: course.code, lessonCode: section.code,
            teacherName: teachers, detailText: nil, credit: section.credits ?? 0,
            dateTimePlacePersonText: section.dateTimePlacePersonText?.joined(separator: "\n"),
            lectures: lectures
        )
    }
}
