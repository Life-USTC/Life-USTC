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
        at date: Date = .now, isCurrent: () -> Bool,
        save: (ModelContext) throws -> Void = { try $0.save() },
        authenticate: () async throws -> Bool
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

        // The writer stages the complete import without touching the current view context.
        let writer = ModelContext(container)
        writer.autosaveEnabled = false
        let deferSave: (ModelContext) throws -> Void = { _ in }

        do {
            let terms = try await catalog.terms(validate: validate)
            try validate()
            // Read the active term first while preserving the public picker order.
            var importing = terms.filter { $0.contains(date) }
            if studentType == .undergraduate {
                let active = Set(importing.map(\.id))
                importing += terms.filter { !active.contains($0.id) }
            }
            guard !importing.isEmpty else {
                try LocalLearningReceipt.recordPublicTerms(in: writer)
                _ = try stage(terms, in: writer)
                try validate()
                try save(writer)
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
            let semesters = try stage(terms, in: writer)
            var confirmed: [String: Set<Int>] = [:]
            for term in importing {
                try validate()
                guard let semester = semesters[term.id] else { throw URLError(.badServerResponse) }
                let enrollment = try await school.read(term.id, catalog: catalog, validate: validate)
                try validate()
                guard enrollment.isComplete else { throw URLError(.cannotParseResponse) }
                let choices = additional[semester.jw_id]
                let ids = curriculumCourseIDs(enrollment.ids, adding: choices)
                let extras = Set(choices ?? []).subtracting(enrollment.ids)
                try await updateCourse(
                    semester: semester, courseIDs: ids, service: catalog, context: writer,
                    extraIDs: extras, owner: owner, validate: validate, save: deferSave
                )
                if choices != nil { confirmed[semester.jw_id] = Set(ids) }
            }
            try validate()
            try owner.removeDeselected(keeping: confirmed, in: writer, save: deferSave)
            try validate()
            try save(writer)
        } catch {
            writer.rollback()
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

    /// Stage all validated public terms in the writer before adding courses.
    private func stage(_ terms: [USTCCurriculumCatalog.Term], in context: ModelContext) throws -> [Int: Semester] {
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
        return saved
    }
}
