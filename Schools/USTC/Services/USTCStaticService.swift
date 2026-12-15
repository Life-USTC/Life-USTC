//
//  USTCStaticService.swift
//  Life@USTC
//
//  Typed service client for static.life-ustc.tiankaima.dev
//  (pre-scraped curriculum data). Does NOT require authentication.
//

import Foundation
import LifeClientCore

/// Compatibility reader for the retired static files and their parser fixtures.
/// Live course selection and timetable imports use USTCCurriculumCatalog.
struct USTCStaticService {
    let session: URLSession
    let baseURL: URL
    private var connection: ClientCoreSchool { ClientCoreSchool(session: session) }

    init(
        session: URLSession,
        baseURL: URL = URL(string: "https://static.life-ustc.tiankaima.dev")!
    ) {
        self.session = session
        self.baseURL = baseURL
    }

    // MARK: - Semesters

    /// Fetch semester list.
    func fetchSemesters() async throws -> [USTCStaticSemester] {
        let data = try await fetchSemestersData()
        return try USTCStatic.parseSemesters(data)
    }

    func fetchSemestersData() async throws -> Data {
        try await connection.fetchStaticSemesters(baseURL: baseURL)
    }

    // MARK: - Course List

    /// Fetch course list for a semester (used for graduate course matching).
    func fetchCourseList(semesterId: String) async throws -> [USTCStaticCourseListItem] {
        let data = try await fetchCourseListData(semesterId: semesterId)
        return try USTCStatic.parseCourseList(data)
    }

    /// Requires CAS login before establishing the graduate app session.
    func establishGraduateAppSession() async throws {
        try await connection.establishGraduateAppSession()
    }

    /// Requires the graduate app login cookies to be established on the session.
    func fetchGraduateCourseIDs(semesterId: String) async throws -> [Int] {
        try await connection.fetchGraduateCourseIDs(baseURL: baseURL, semesterID: semesterId)
    }

    private func fetchCourseListData(semesterId: String) async throws -> Data {
        try await connection.fetchStaticCourseList(baseURL: baseURL, semesterID: semesterId)
    }

    // MARK: - Course Detail

    /// Fetch full course detail including lectures.
    func fetchCourse(semesterId: String, courseId: Int) async throws -> USTCStaticCourse {
        let data = try await connection.fetchStaticCourse(baseURL: baseURL, semesterID: semesterId, courseID: courseId)
        return try USTCStatic.parseCourse(data)
    }
}
