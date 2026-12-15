//
//  USTCExamHelper.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/2/24.
//

import Foundation
import LifeClientCore
import SwiftData

struct USTCExamSchedule {
    let day: Date
    let clock: CampusTimeRange

    init?(_ value: String) {
        // Isolate the date before reading clocks. A start-only row can otherwise
        // turn its month and day into a second, invented time.
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let day = ProductCalendar.date(from: String(text.prefix(10))) else { return nil }
        self.day = day

        let fields = text.dropFirst(10).split(maxSplits: 1, omittingEmptySubsequences: false) {
            "-–—~～至".contains($0)
        }
        clock = CampusTimeRange(start: Self.time(fields.first), end: Self.time(fields.dropFirst().first))
    }

    private static func time(_ field: Substring?) -> Int? {
        field?.split(whereSeparator: \.isWhitespace).last.flatMap(CampusTimeRange.hhmm)
    }
}

extension USTCSchool {
    @MainActor
    static func updateExam() async throws {
        if SwiftDataStack.isPresentingDemo { return }

        // Prefer server data when authenticated
        if ServerClient.shared.isAuthenticated {
            AppLogger.logger(for: "USTCExam").info("Using server for exam update")
            try await ServerDataProvider.updateExams()
            return
        }

        AppLogger.logger(for: "USTCExam").info("Importing local university exams")
        @LoginClient(.ustcAAS) var ustcAASClient: USTCAASClient
        let container = SwiftDataStack.modelContainer
        let revision = ServerClient.shared.sessionRevision
        let session = ustcAASClient.state.session
        try await USTCExamRefresh.shared.run(
            in: container,
            isCurrent: {
                !SwiftDataStack.isPresentingDemo && SwiftDataStack.modelContainer === container
                    && !ServerClient.shared.isAuthenticated && ServerClient.shared.sessionRevision == revision
                    && ustcAASClient.state.session == session
            },
            authenticate: { try await _ustcAASClient.requireLogin() },
            fetch: { try await USTCAASService().fetchExams() }
        )
    }
}

@MainActor
final class USTCExamRefresh {
    static let shared = USTCExamRefresh(preferences: .standard)
    private let preferences: UserDefaults
    private var latest = UUID()

    init(preferences: UserDefaults) {
        self.preferences = preferences
    }

    func run(
        in container: ModelContainer,
        isCurrent: () -> Bool,
        authenticate: () async throws -> Bool,
        fetch: () async throws -> [USTCExamEntry],
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) async throws {
        guard !Task.isCancelled, isCurrent() else { throw CancellationError() }
        let request = UUID()
        latest = request
        var universitySession: UUID?
        func validate() throws {
            guard !Task.isCancelled, latest == request, isCurrent() else { throw CancellationError() }
            if let universitySession, universitySession != USTCLearningSession.current(in: preferences) {
                throw CancellationError()
            }
        }

        let rows: [USTCExamEntry]
        do {
            let authenticated = try await authenticate()
            try validate()
            guard authenticated else { throw USTCServiceError.notAuthenticated }
            universitySession = USTCLearningSession.forImport(in: preferences)
            rows = try await fetch()
        } catch {
            try validate()
            throw error
        }
        try validate()
        guard let universitySession, !rows.isEmpty else { return }

        let writer = ModelContext(container)
        writer.autosaveEnabled = false
        do {
            try apply(rows, session: universitySession, to: writer)
            try validate()
            if writer.hasChanges { try save(writer) }
        } catch {
            writer.rollback()
            throw error
        }
    }

    // The university table may omit prior exams. Change only the rows it returned.
    private func apply(_ rows: [USTCExamEntry], session: UUID, to writer: ModelContext) throws {
        struct Key: Hashable {
            let code, name, type: String
        }
        var exams: [Key: Exam] = [:]
        for exam in try writer.fetch(FetchDescriptor<Exam>()) {
            let key = Key(code: exam.lessonCode, name: exam.courseName, type: exam.typeName)
            if exams[key] == nil { exams[key] = exam }
        }
        var started = false
        for row in rows {
            guard let schedule = USTCExamSchedule(row.dateTime) else { continue }
            if !started {
                try LocalLearningReceipt.beginImport(session: session, in: writer)
                started = true
            }
            let start = schedule.clock.startDate(on: schedule.day)
            let completion = schedule.clock.completion(on: schedule.day)
            let key = Key(code: row.lessonCode, name: row.courseName, type: row.examType)
            if let exam = exams[key] {
                exam.startDate = start ?? schedule.day
                exam.endDate = completion
                exam.hasStartTime = start != nil
                exam.hasEndTime = schedule.clock.end != nil
                exam.classRoomName = row.roomName
                exam.classRoomBuildingName = row.buildingName
                exam.classRoomDistrict = row.district
                exam.detailText = row.detail
            } else {
                let exam = Exam(
                    lessonCode: row.lessonCode, courseName: row.courseName, typeName: row.examType,
                    startDate: start ?? schedule.day, endDate: completion,
                    hasStartTime: start != nil, hasEndTime: schedule.clock.end != nil,
                    classRoomName: row.roomName, classRoomBuildingName: row.buildingName,
                    classRoomDistrict: row.district, description: row.detail
                )
                writer.insert(exam)
                exams[key] = exam
            }
        }
    }
}
