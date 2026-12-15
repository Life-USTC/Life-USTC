//
//  USTC+BBHomeworkDelegate.swift
//  Life@USTC
//
//  Created by TianKai Ma on 2023/12/1.
//

import Foundation
import LifeClientCore
import SwiftData

extension USTCSchool {
    @MainActor
    static func updateHomework() async throws {
        if SwiftDataStack.isPresentingDemo { return }

        @LoginClient(.ustcBlackboard) var blackboardClient

        let revision = ServerClient.shared.sessionRevision
        try await BlackboardHomeworkRefresh.shared.run(
            in: SwiftDataStack.modelContext,
            isCurrent: { !SwiftDataStack.isPresentingDemo && ServerClient.shared.sessionRevision == revision },
            authenticate: { try await _blackboardClient.requireLogin() },
            fetch: { try await USTCBlackboardService().fetchCalendarEvents() }
        )
    }

    @MainActor
    static func replaceHomework(
        with events: [USTCBlackboardSelectedCalendarEvent],
        in context: ModelContext,
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) throws {
        struct Assignment: Hashable {
            let title: String
            let course: String
        }
        // Blackboard's selected calendar can repeat an assignment. The last valid deadline wins.
        var deadlines: [Assignment: Date] = [:]
        for event in events {
            guard let dueDate = USTCBlackboardService.parseDate(event.endDate) else { continue }
            deadlines[Assignment(title: event.title, course: event.courseName)] = dueDate
        }
        // Only a genuinely empty calendar can clear the entire cache.
        guard events.isEmpty || !deadlines.isEmpty else {
            throw BaseError.runtimeError("No readable deadlines in the Blackboard calendar response")
        }

        // Keep unrelated edits out of the transaction, including a rollback after a failed save.
        let writer = ModelContext(context.container)
        writer.autosaveEnabled = false
        for homework in try writer.fetch(FetchDescriptor<Homework>()) {
            let key = Assignment(title: homework.title, course: homework.courseName)
            if let date = deadlines.removeValue(forKey: key) {
                if date != homework.dueDate { homework.dueDate = date }
            } else {
                writer.delete(homework)
            }
        }
        for (assignment, date) in deadlines {
            writer.insert(Homework(title: assignment.title, courseName: assignment.course, dueDate: date))
        }
        try Task.checkCancellation()
        guard writer.hasChanges else { return }
        do {
            try save(writer)
        } catch {
            writer.rollback()
            throw error
        }
    }
}

@MainActor
final class BlackboardHomeworkRefresh {
    static let shared = BlackboardHomeworkRefresh()
    private var activeRequest: UUID?

    func invalidate() {
        activeRequest = nil
    }

    func run(
        in context: ModelContext,
        isCurrent: () -> Bool,
        authenticate: () async throws -> Bool,
        fetch: () async throws -> [USTCBlackboardSelectedCalendarEvent]
    ) async throws {
        guard !Task.isCancelled, isCurrent() else { throw CancellationError() }
        let request = UUID()
        activeRequest = request
        defer {
            if activeRequest == request { activeRequest = nil }
        }
        func validate() throws {
            guard !Task.isCancelled, activeRequest == request, isCurrent() else { throw CancellationError() }
        }

        let events: [USTCBlackboardSelectedCalendarEvent]
        do {
            let authenticated = try await authenticate()
            try validate()
            guard authenticated else { throw BaseError.runtimeError("Blackboard sign-in failed") }
            events = try await fetch()
        } catch {
            try validate()
            throw error
        }
        try validate()
        try USTCSchool.replaceHomework(with: events, in: context)
    }
}
