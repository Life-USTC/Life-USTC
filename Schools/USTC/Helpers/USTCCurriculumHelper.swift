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
    service: any USTCCourseSource,
    context: ModelContext,
    extraIDs: Set<Int> = [],
    owner: USTCExtraCourseOwner? = nil,
    validate: () throws -> Void = { try Task.checkCancellation() },
    save: (ModelContext) throws -> Void = { try $0.save() }
) async throws {
    for courseID in courseIDs {
        try validate()
        let parsed = try await service.fetchCourse(semesterId: semester.jw_id, courseId: courseID)
        try validate()
        guard try stageCourse(parsed, semester: semester, in: context,
                              isExtra: extraIDs.contains(parsed.id), owner: owner) else { continue }
        // Save the course and its complete set of replacement lectures together.
        do {
            try save(context)
        } catch {
            context.rollback()
            throw error
        }
    }
}

@MainActor
func stageCourse(
    _ parsed: USTCStaticCourse, semester: Semester, in context: ModelContext,
    isExtra: Bool, owner: USTCExtraCourseOwner?
) throws -> Bool {
    let courseID = parsed.id
    var preserveExisting = false
    let course = try context.upsert(
        predicate: #Predicate<Course> { $0.jw_id == courseID },
        update: { existing in
            if isExtra && owner?.owns(existing) != true {
                preserveExisting = true
                return
            }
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
    if preserveExisting { return false }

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
    }

    if isExtra { owner?.record(course) }
    return true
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
        AppLogger.logger(for: "USTCCurriculum").info("Importing local university timetable")
        try await updateCurriculumFromUSTC()
    }

    @MainActor
    static func updateCurriculumFromUSTC() async throws {
        @AppStorage("ustcStudentType", store: .appGroup) var ustcStudentType: USTCStudentType = .graduate
        @AppStorage(AdditionalCourseSelection.key) var additionalCourses: [String: [Int]] = [:]
        let revision = ServerClient.shared.sessionRevision
        let studentType = ustcStudentType
        let additional = additionalCourses
        try await USTCCurriculumRefresh.shared.run(
            in: SwiftDataStack.container(forDemo: false), studentType: studentType, additional: additional,
            isCurrent: {
                !SwiftDataStack.isPresentingDemo && !ServerClient.shared.isAuthenticated
                    && ServerClient.shared.sessionRevision == revision
                    && ustcStudentType == studentType && additionalCourses == additional
            },
            authenticate: {
                switch studentType {
                case .undergraduate:
                    return try await LoginClient(USTCAASClient.ustcAAS).requireLogin()
                case .graduate:
                    return try await LoginClient(USTCCASClient.ustcCAS).requireLogin()
                }
            }
        )
    }
}
