import Foundation
import LifeClientCore
import SwiftData

/// Stores complete server learning snapshots for the timetable and widgets.
@MainActor
enum ServerDataProvider {
    private static var curriculumRefresh = UUID()
    private static var examRefresh = UUID()

    /// Fetches once and replaces curriculum and exams together after every
    /// subscribed section has loaded successfully.
    static func refreshLearningData(
        client: ServerClient = .shared,
        context: ModelContext? = nil
    ) async throws {
        guard client.isAuthenticated else { return }
        let revision = client.sessionRevision
        let refresh = UUID()
        curriculumRefresh = refresh
        examRefresh = refresh
        let sections = try await fetchSubscribedSections(client: client, revision: revision)
        try Task.checkCancellation()
        guard revision == client.sessionRevision,
              refresh == curriculumRefresh, refresh == examRefresh else {
            throw CancellationError()
        }
        try writeSnapshot(context: context) { context, _ in
            try replaceCurriculum(sections, in: context)
            try replaceExams(sections, in: context)
        }
    }

    static func updateCurriculum(
        client: ServerClient = .shared,
        context: ModelContext? = nil
    ) async throws {
        guard client.isAuthenticated else { return }
        let revision = client.sessionRevision
        let refresh = UUID()
        curriculumRefresh = refresh
        let sections = try await fetchSubscribedSections(client: client, revision: revision)
        try Task.checkCancellation()
        guard revision == client.sessionRevision, refresh == curriculumRefresh else {
            throw CancellationError()
        }

        try writeSnapshot(context: context) { context, replacingLocal in
            if replacingLocal { try deleteExams(context) }
            try replaceCurriculum(sections, in: context)
        }
    }

    static func updateExams(
        client: ServerClient = .shared,
        context: ModelContext? = nil
    ) async throws {
        guard client.isAuthenticated else { return }
        let revision = client.sessionRevision
        let refresh = UUID()
        examRefresh = refresh
        let subscriptions = try await subscribedSections(client: client, revision: revision)
        // The workspace endpoint projects all active exams, but omits retired sections.
        // Retain each subscribed historical section's exams just like a combined refresh.
        let retired = subscriptions.filter { $0.retiredAt != nil }
        guard Set(subscriptions.map(\.id)).count == subscriptions.count else {
            throw ServerError.incompleteExamSnapshot
        }
        let active = Dictionary(uniqueKeysWithValues: subscriptions.lazy
            .filter { $0.retiredAt == nil }.map { ($0.id, $0.jwId) })
        try Task.checkCancellation()
        guard revision == client.sessionRevision, refresh == examRefresh else { throw CancellationError() }
        let exams = active.isEmpty ? [] : try await client.fetchAllSubscribedExams(
            filters: .init(includeDateUnknown: false), expectedRevision: revision
        )
        guard exams.allSatisfy({ $0.sectionId == $0.section.id && active[$0.sectionId] == $0.section.jwId }) else {
            throw ServerError.incompleteExamSnapshot
        }
        let historical = try await fetchDetails(retired, client: client, revision: revision)
        var seen = Set(exams.map(\.id))
        for (section, detail) in zip(retired, historical) {
            guard section.id == detail.id, section.jwId == detail.jwId,
                  (detail.exams ?? []).allSatisfy({ seen.insert($0.id).inserted }) else {
                throw ServerError.incompleteExamSnapshot
            }
        }
        try Task.checkCancellation()
        guard revision == client.sessionRevision, refresh == examRefresh else {
            throw CancellationError()
        }
        try writeSnapshot(context: context) { context, replacingLocal in
            if replacingLocal { try deleteCurriculum(context) }
            try replaceExams(historical, active: exams, in: context)
        }
    }

    /// Validate only the production store, even if a demo is on screen.
    static func canReuseOnLaunch(
        signedIn: Bool, localSession: UUID?, context: ModelContext?
    ) throws -> Bool {
        let reader = context ?? ModelContext(SwiftDataStack.container(forDemo: false))
        let receipts = try reader.fetch(FetchDescriptor<LocalLearningReceipt>())
        if signedIn { return receipts.isEmpty }
        guard let localSession else { return false }
        return receipts.count == 1 && receipts.first?.session == localSession
    }

    /// Clears the learning cache when its owner or backend changes. Grades,
    /// Blackboard homework and feeds belong to separate data sources.
    static func clearCachedLearningData(context: ModelContext? = nil) throws {
        curriculumRefresh = UUID()
        examRefresh = UUID()
        try writeSnapshot(context: context) { context, _ in
            try deleteCurriculum(context)
            try deleteExams(context)
        }
    }

    private static func replaceCurriculum(_ sections: [ServerSectionDetail], in context: ModelContext) throws {
        try deleteCurriculum(context)
        guard !sections.isEmpty else { return }
        let curriculum = Curriculum()
        context.insert(curriculum)

        let bySemester = Dictionary(grouping: sections) { $0.semester?.id }
        for (_, semesterSections) in bySemester {
            let info = semesterSections.first?.semester
            let semester = Semester(
                jw_id: info.map { String($0.jwId ?? $0.id) } ?? "unknown",
                name: info?.nameCn ?? "Semester unavailable".localized,
                startDate: info?.startDate ?? .distantPast,
                endDate: info?.endDate ?? .distantFuture
            )
            context.insert(semester)
            semester.curriculum = curriculum

            for section in semesterSections {
                let courseName = section.course?.nameCn ?? section.code
                let teacherNames = section.teachers?.map(\.nameCn).joined(separator: ", ") ?? ""
                let course = Course(
                    jw_id: section.jwId,
                    name: courseName,
                    courseCode: section.course?.code ?? "",
                    lessonCode: section.code,
                    teacherName: teacherNames,
                    credit: section.credits ?? 0
                )
                context.insert(course)
                course.semester = semester

                for schedule in section.schedules ?? [] {
                    let clock = schedule.clock
                    guard let lectureDate = meetingDate(schedule, semester: info),
                          let startDate = clock.startDate(on: lectureDate),
                          let endDate = clock.endDate(on: lectureDate) else { continue }

                    let lecture = Lecture(
                        startDate: startDate, endDate: endDate,
                        name: courseName, location: schedule.location ?? "",
                        teacherName: teacherNames, periods: schedule.periods ?? 0,
                        startIndex: schedule.startUnit, endIndex: schedule.endUnit
                    )
                    context.insert(lecture)
                    lecture.course = course
                }
            }
        }
    }

    private static func replaceExams(
        _ sections: [ServerSectionDetail], active: [ServerWorkspaceExam] = [], in context: ModelContext
    ) throws {
        func insert(code: String, name: String?, on date: Date?, clock: CampusTimeRange,
                    batch: NamedEntity?, rooms: [ServerExamRoom]?, mode: String?) {
            // Keep undated exams in the workspace. The widget requires a real campus date.
            guard let date else { return }
            let start = clock.startDate(on: date)
            context.insert(Exam(
                lessonCode: code, courseName: name ?? code, typeName: batch?.nameCn ?? "",
                startDate: start ?? ProductCalendar.dayStart(date), endDate: clock.completion(on: date),
                hasStartTime: start != nil, hasEndTime: clock.end != nil,
                classRoomName: rooms?.roomSummary ?? "", classRoomBuildingName: "", classRoomDistrict: "",
                description: mode ?? ""
            ))
        }

        try deleteExams(context)
        for exam in active {
            insert(code: exam.section.code, name: exam.section.course.nameCn, on: exam.examDate,
                   clock: exam.clock, batch: exam.examBatch, rooms: exam.examRooms, mode: exam.examMode)
        }
        for section in sections {
            for entry in section.exams ?? [] {
                insert(code: section.code, name: section.course?.nameCn, on: entry.examDate.flatMap(ProductCalendar.date(from:)),
                       clock: CampusTimeRange(start: entry.startTime, end: entry.endTime), batch: entry.examBatch,
                       rooms: entry.examRooms, mode: entry.examMode)
            }
        }
    }

    private static func subscribedSections(
        client: ServerClient, revision: UUID
    ) async throws -> [ServerSubscribedSection] {
        try Task.checkCancellation()
        let response: CalendarSubscriptionResponse = try await client.request(.getSubscriptions, expectedRevision: revision)
        return response.subscription?.sections ?? []
    }

    private static func fetchSubscribedSections(
        client: ServerClient, revision: UUID
    ) async throws -> [ServerSectionDetail] {
        let sections = try await subscribedSections(client: client, revision: revision)
        return try await fetchDetails(sections, client: client, revision: revision)
    }

    private static func fetchDetails(
        _ sections: [ServerSubscribedSection], client: ServerClient, revision: UUID
    ) async throws -> [ServerSectionDetail] {
        var details: [ServerSectionDetail] = []
        for section in sections {
            let detail: ServerSectionDetail = try await client.request(
                .getSection(jwId: String(section.jwId)), expectedRevision: revision
            )
            details.append(detail)
        }
        return details
    }

    private static func writeSnapshot(
        context: ModelContext?,
        _ update: (ModelContext, Bool) throws -> Void
    ) throws {
        // Use a dedicated context so rollback never discards an unrelated edit
        // waiting to autosave in the app's main context. Tests inject their own.
        // The displayed container may switch to demo while a request is in
        // flight. Server snapshots and ownership cleanup always target live data.
        let writer = context ?? ModelContext(SwiftDataStack.container(forDemo: false))
        do {
            try writer.transaction {
                // A standalone refresh must never adopt the other half of a local snapshot.
                let receipts = try writer.fetch(FetchDescriptor<LocalLearningReceipt>())
                for receipt in receipts { writer.delete(receipt) }
                try update(writer, !receipts.isEmpty)
            }
        } catch {
            writer.rollback()
            throw error
        }
    }

    private static func deleteExams(_ context: ModelContext) throws {
        for exam in try context.fetch(FetchDescriptor<Exam>()) { context.delete(exam) }
    }

    private static func deleteCurriculum(_ context: ModelContext) throws {
        for lecture in try context.fetch(FetchDescriptor<Lecture>()) { context.delete(lecture) }
        for course in try context.fetch(FetchDescriptor<Course>()) { context.delete(course) }
        for semester in try context.fetch(FetchDescriptor<Semester>()) { context.delete(semester) }
        for curriculum in try context.fetch(FetchDescriptor<Curriculum>()) { context.delete(curriculum) }
    }

    nonisolated static func meetingDate(_ schedule: ServerScheduleEntry, semester: ServerSemester?) -> Date? {
        if let date = schedule.date { return ProductCalendar.date(from: date) }
        guard let start = semester?.startDate,
              let weekIndex = schedule.weekIndex, weekIndex >= 1,
              (1...7).contains(schedule.weekday) else { return nil }
        let calendar = ProductCalendar.calendar
        let startDay = calendar.startOfDay(for: start)
        // API weekdays remain Mon1...Sun7 inside a Sunday-first teaching week.
        guard let week = try? ClientCalendar.teachingWeekBounds(
            semesterStart: ClientCalendar.shanghaiDate(at: start), weekIndex: weekIndex, firstWeekday: .sunday
        ),
              let weekStart = ProductCalendar.date(from: week.from),
              let date = calendar.date(byAdding: .day, value: schedule.weekday % 7, to: weekStart),
              date >= startDay,
              semester?.endDate.map({ date <= calendar.startOfDay(for: $0) }) ?? true
        else { return nil }
        return date
    }
}
