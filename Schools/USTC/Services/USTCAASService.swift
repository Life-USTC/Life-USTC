//
//  USTCAASService.swift
//  Life@USTC
//
//  Typed service client for jw.ustc.edu.cn (Academic Affairs System).
//  Requires an authenticated URLSession (cookies set by CAS login).
//

import Foundation
import LifeClientCore

/// Provides typed access to jw.ustc.edu.cn APIs.
/// Establish the AAS session after CAS login before fetching authenticated data.
struct USTCAASService {
    let session: URLSession
    private var connection: ClientCoreSchool { ClientCoreSchool(session: session) }

    init(session: URLSession = .shared) {
        self.session = session
    }

    func establishSession() async throws -> Bool {
        try await connection.establishAASSession()
    }

    // MARK: - Student ID

    /// Extract the student ID from the course-table redirect URL.
    func fetchStudentID() async throws -> String {
        try await connection.fetchStudentID()
    }

    // MARK: - Course Table

    /// Fetch lesson IDs for a given semester.
    func fetchLessonIDs(semesterID: String, studentID: String) async throws -> [Int] {
        guard let semester = Int(semesterID) else {
            throw USTCServiceError.parseError("Invalid semester ID")
        }
        let data = try await connection.fetchCourseTable(semesterID: semester, studentID: studentID)
        return try USTCCourseTable.parse(data)
    }

    // MARK: - Exams

    /// Parse exam data from the HTML table at /for-std/exam-arrange.
    func fetchExams() async throws -> [USTCExamEntry] {
        let data = try await connection.fetchExamTable()
        return try USTCAcademic.parseExams(data)
    }

    // MARK: - Scores

    func fetchScores(trainTypeId: Int = 1) async throws -> USTCScoreReport {
        let data = try await connection.fetchScoreList(trainTypeID: trainTypeId)
        return try USTCAcademic.parseScores(data)
    }

    // MARK: - Schedule Table (POST)

    /// Fetch detailed schedule from ws/schedule-table/datum.
    func fetchScheduleTable(semesterID: String, studentID: String) async throws -> Data {
        try await connection.fetchScheduleTable(semesterID: semesterID, studentID: studentID)
    }
}

// MARK: - Error

enum USTCServiceError: LocalizedError {
    case notAuthenticated
    case parseError(String)
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "Not logged in to USTC"
        case .parseError(let msg):
            return "Parse error: \(msg)"
        case .networkError(let error):
            return error.localizedDescription
        }
    }
}
