import Foundation
import LifeClientCore
import SwiftData
import SwiftUI

func curriculumCourseIDs(_ enrolled: [Int], adding additional: [Int]?) -> [Int] {
    // The graduate list can contain repeated matches. Keep the original
    // request sequence unless the user has an additional-course selection.
    guard let additional else { return enrolled }
    var seen = Set<Int>()
    return (enrolled + additional).filter { seen.insert($0).inserted }
}

@MainActor
func updateCourse(
    semester: Semester,
    courseIDs: [Int],
    service: USTCStaticService = USTCStaticService(),
    context: ModelContext,
    validate: () throws -> Void = { try Task.checkCancellation() },
    save: (ModelContext) throws -> Void = { try $0.save() }
) async throws {
    for courseID in courseIDs {
        try validate()
        let parsed = try await service.fetchCourse(semesterId: semester.jw_id, courseId: courseID)
        try validate()
        let courseID = parsed.id

        // Save the course and its complete set of replacement lectures together.
        let course = try context.upsert(
            predicate: #Predicate<Course> { $0.jw_id == courseID },
            update: { existing in
                existing.name = parsed.name
                existing.courseCode = parsed.courseCode
                existing.lessonCode = parsed.lessonCode
                existing.teacherName = parsed.teacherName
                existing.detailText = parsed.detailText
                existing.credit = parsed.credit
                existing.additionalInfo = [:]
                existing.dateTimePlacePersonText = parsed.dateTimePlacePersonText
                existing.semester = semester

                for lecture in existing.lectures {
                    context.delete(lecture)
                }
                existing.lectures = []
            },
            create: {
                let newCourse = Course(
                    jw_id: courseID,
                    name: parsed.name,
                    courseCode: parsed.courseCode,
                    lessonCode: parsed.lessonCode,
                    teacherName: parsed.teacherName,
                    description: parsed.detailText,
                    credit: parsed.credit,
                    additionalInfo: [:],
                    dateTimePlacePersonText: parsed.dateTimePlacePersonText
                )
                newCourse.semester = semester
                return newCourse
            },
            save: false
        )

        for item in parsed.lectures {
            let lecture = Lecture(
                startDate: Date(timeIntervalSince1970: item.startDate),
                endDate: Date(timeIntervalSince1970: item.endDate),
                name: item.name,
                location: item.location,
                teacherName: item.teacherName,
                periods: item.periods,
                additionalInfo: [:],
                startIndex: item.startIndex,
                endIndex: item.endIndex
            )

            context.insert(lecture)
            lecture.course = course
            course.lectures.append(lecture)
        }

        do {
            try save(context)
        } catch {
            context.rollback()
            throw error
        }
    }
}

@MainActor
private func undergraduateCourseIDs(semesterID: String, validate: () throws -> Void) async throws -> [Int] {
    @LoginClient(.ustcAAS) var ustcAASClient: USTCAASClient

    if try await !_ustcAASClient.requireLogin() {
        throw BaseError.runtimeError("UstcUgAAS Not logined")
    }

    try validate()
    let service = USTCAASService()
    let studentID = try await service.fetchStudentID()
    try validate()
    return try await service.fetchLessonIDs(semesterID: semesterID, studentID: studentID)
}

@MainActor
private func graduateCourseIDs(semesterID: String, validate: () throws -> Void) async throws -> [Int] {
    @LoginClient(.ustcCAS) var casClient: USTCCASClient

    if !(try await _casClient.requireLogin()) {
        throw BaseError.runtimeError("UstcCAS Not logined")
    }

    try validate()
    let service = USTCStaticService()
    try await service.establishGraduateAppSession()
    try validate()
    return try await service.fetchGraduateCourseIDs(semesterId: semesterID)
}

extension USTCSchool {
    @MainActor
    static func updateCurriculum() async throws {
        if SwiftDataStack.isPresentingDemo { return }

        // Prefer server data when authenticated
        if ServerClient.shared.isAuthenticated {
            AppLogger.logger(for: "USTCCurriculum").info("Using server for curriculum update")
            try await ServerDataProvider.updateCurriculum()
            return
        }

        // This import is local. A newly signed-in account must never inherit it.
        AppLogger.logger(for: "USTCCurriculum").info("Using USTC scraping for curriculum update")
        try await updateCurriculumFromUSTC()
    }

    @MainActor
    static func updateCurriculumFromUSTC() async throws {
        @AppStorage("ustcStudentType", store: .appGroup) var ustcStudentType: USTCStudentType = .graduate
        @AppStorage("USTCAdditionalCourseIDList") var additionalCourseIDList: [String: [Int]] = [:]
        let revision = ServerClient.shared.sessionRevision
        func validate() throws {
            try Task.checkCancellation()
            guard !SwiftDataStack.isPresentingDemo, !ServerClient.shared.isAuthenticated,
                  ServerClient.shared.sessionRevision == revision else { throw CancellationError() }
        }

        try validate()
        let semesters = try await USTCStaticService().fetchSemesters()
        try validate()
        // A failed import must never roll back unrelated edits in the main context.
        let context = ModelContext(SwiftDataStack.container(forDemo: false))
        context.autosaveEnabled = false
        let curriculum = try context.upsert(
            predicate: #Predicate<Curriculum> { $0.uniqueID == 0 },
            update: { _ in },
            create: { Curriculum() }
        )

        for item in semesters {
            try validate()
            let semesterID = item.id
            let semesterName = item.name
            let semesterStartDate = Date(timeIntervalSince1970: item.startDate)
            let semesterEndDate = Date(timeIntervalSince1970: item.endDate)

            let semester = try context.upsert(
                predicate: #Predicate<Semester> { $0.jw_id == semesterID },
                update: { existing in
                    existing.name = semesterName
                    existing.startDate = semesterStartDate
                    existing.endDate = semesterEndDate
                },
                create: {
                    Semester(
                        jw_id: semesterID,
                        name: semesterName,
                        startDate: semesterStartDate,
                        endDate: semesterEndDate
                    )
                },
                save: false
            )

            semester.curriculum = curriculum
            try context.save()

            let enrolled: [Int]
            switch ustcStudentType {
            case .undergraduate:
                enrolled = try await undergraduateCourseIDs(semesterID: semesterID, validate: validate)
            case .graduate:
                guard semester.isCurrent else { continue }
                enrolled = try await graduateCourseIDs(semesterID: semesterID, validate: validate)
            }
            try validate()
            let ids = curriculumCourseIDs(enrolled, adding: additionalCourseIDList[semesterID])
            try await updateCourse(semester: semester, courseIDs: ids, context: context, validate: validate)
        }

        try validate()
    }
}
