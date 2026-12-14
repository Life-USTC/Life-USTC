import Foundation
import LifeClientCore
import SwiftData

/// Imports school enrollments into the local timetable. Login and enrollment
/// requests use the school session. Public catalog reads stay anonymous.
@MainActor
final class USTCCurriculumRefresh {
    static let shared = USTCCurriculumRefresh()

    private let catalog: USTCCurriculumCatalog
    private let schoolSession: URLSession
    private let preferences: UserDefaults
    private var activeRequest: UUID?

    init(
        catalog: USTCCurriculumCatalog = .shared, schoolSession: URLSession = .shared,
        preferences: UserDefaults = .standard
    ) {
        self.catalog = catalog
        self.schoolSession = schoolSession
        self.preferences = preferences
    }

    func invalidate() {
        activeRequest = nil
    }

    func run(
        in container: ModelContainer, studentType: USTCStudentType, additional: [String: [Int]],
        at date: Date = .now, isCurrent: () -> Bool, authenticate: () async throws -> Bool
    ) async throws {
        guard !Task.isCancelled, isCurrent() else { throw CancellationError() }
        let request = UUID()
        activeRequest = request
        var universitySession: UUID?
        defer {
            if activeRequest == request { activeRequest = nil }
        }
        func validate() throws {
            guard !Task.isCancelled, activeRequest == request, isCurrent() else { throw CancellationError() }
            if let universitySession, universitySession != USTCLearningSession.current(in: preferences) {
                throw CancellationError()
            }
        }

        do {
            let terms = try await catalog.terms(validate: validate)
            try validate()
            // A future term may already be public before its enrollment is available.
            // Save today's timetable first, without changing the catalog or picker order.
            var importing = terms.filter { $0.contains(date) }
            if studentType == .undergraduate {
                let active = Set(importing.map(\.id))
                importing += terms.filter { !active.contains($0.id) }
            }
            // An isolated writer keeps a failed import from rolling back edits in the main context.
            let writer = ModelContext(container)
            writer.autosaveEnabled = false
            guard !importing.isEmpty else {
                try LocalLearningReceipt.recordPublicTerms(in: writer)
                _ = try store(terms, in: writer)
                return
            }

            let authenticated = try await authenticate()
            try validate()
            guard authenticated else { throw USTCServiceError.notAuthenticated }
            let session = USTCLearningSession.forImport(in: preferences)
            universitySession = session
            let school = try await prepare(studentType)
            try validate()
            let owner = USTCExtraCourseOwner(session: session, studentType: studentType, studentID: school.studentID)
            try LocalLearningReceipt.beginImport(session: session, in: writer)
            let semesters = try store(terms, in: writer)
            var confirmed: [String: Set<Int>] = [:]
            for term in importing {
                try validate()
                guard let semester = semesters[term.id] else { throw URLError(.badServerResponse) }
                let enrollment = try await school.read(term.id, catalog: catalog, validate: validate)
                try validate()
                let choices = additional[semester.jw_id]
                let ids = curriculumCourseIDs(enrollment.ids, adding: choices)
                let extras = Set(choices ?? []).subtracting(enrollment.ids)
                try await updateCourse(
                    semester: semester, courseIDs: ids, service: catalog, context: writer,
                    extraIDs: extras, owner: enrollment.isComplete ? owner : nil, validate: validate
                )
                if enrollment.isComplete && choices != nil { confirmed[semester.jw_id] = Set(ids) }
            }
            try validate()
            try owner.removeDeselected(keeping: confirmed, in: writer)
        } catch {
            try validate()
            throw error
        }
    }

    private enum EnrollmentReader {
        case undergraduate(USTCAASService, String)
        case graduate(ClientCoreSchool)

        var studentID: String? {
            if case let .undergraduate(_, id) = self { return id }
            return nil
        }

        @MainActor
        func read(
            _ id: Int, catalog: USTCCurriculumCatalog, validate: @MainActor () throws -> Void
        ) async throws -> USTCCurriculumEnrollment {
            switch self {
            case let .undergraduate(aas, studentID):
                return try await aas.fetchEnrollment(semesterID: id, studentID: studentID)
            case let .graduate(school):
                return try await catalog.graduateEnrollment(
                    semesterID: id, enrollment: school.fetchGraduateAppCourses, validate: validate
                )
            }
        }
    }

    private func prepare(_ studentType: USTCStudentType) async throws -> EnrollmentReader {
        switch studentType {
        case .undergraduate:
            let aas = USTCAASService(session: schoolSession)
            return .undergraduate(aas, try await aas.fetchStudentID())
        case .graduate:
            let school = ClientCoreSchool(session: schoolSession)
            try await school.establishGraduateAppSession()
            return .graduate(school)
        }
    }

    /// Store all validated public terms together before the first course.
    /// Each course and its lectures then commit in their own transaction.
    private func store(_ terms: [USTCCurriculumCatalog.Term], in context: ModelContext) throws -> [Int: Semester] {
        let curriculum = try context.upsert(
            predicate: #Predicate<Curriculum> { $0.uniqueID == 0 },
            update: { _ in }, create: { Curriculum() }, save: false
        )
        let existing = try context.fetch(FetchDescriptor<Semester>())
        let byID = Dictionary(existing.map { ($0.jw_id, $0) }, uniquingKeysWith: { first, _ in first })
        var saved: [Int: Semester] = [:]
        for term in terms {
            let id = String(term.id)
            let semester: Semester
            if let previous = byID[id] {
                previous.name = term.name
                previous.startDate = term.startDate
                previous.endDate = term.endDate
                semester = previous
            } else {
                semester = Semester(jw_id: id, name: term.name, startDate: term.startDate, endDate: term.endDate)
                context.insert(semester)
            }
            semester.curriculum = curriculum
            saved[term.id] = semester
        }
        try Task.checkCancellation()
        try context.save()
        return saved
    }
}
