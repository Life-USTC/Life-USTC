//
//  USTC+BBHomeworkDelegate.swift
//  Life@USTC
//
//  Created by TianKai Ma on 2023/12/1.
//

import Foundation
import LifeClientCore
import Observation
import SwiftData

extension USTCSchool {
    @MainActor
    static func updateHomework() async throws {
        if SwiftDataStack.isPresentingDemo { return }

        @LoginClient(.ustcBlackboard) var blackboardClient

        let revision = ServerClient.shared.sessionRevision
        let context = SwiftDataStack.modelContext
        try await BlackboardHomeworkRefresh.shared.run(
            in: context,
            isCurrent: {
                !SwiftDataStack.isPresentingDemo && SwiftDataStack.modelContainer === context.container
                    && ServerClient.shared.sessionRevision == revision
            },
            authenticate: { try await _blackboardClient.requireLogin() },
            fetch: { try await USTCBlackboardService().fetchCalendarEvents() }
        )
    }

    @MainActor
    @discardableResult
    static func replaceHomework(
        with events: [USTCBlackboardSelectedCalendarEvent],
        in context: ModelContext,
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) throws -> (context: ModelContext, rows: [Homework]) {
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
        var rows = [Homework]()
        for homework in try writer.fetch(FetchDescriptor<Homework>()) {
            let key = Assignment(title: homework.title, course: homework.courseName)
            if let date = deadlines.removeValue(forKey: key) {
                if date != homework.dueDate { homework.dueDate = date }
                rows.append(homework)
            } else {
                writer.delete(homework)
            }
        }
        for (assignment, date) in deadlines {
            let homework = Homework(title: assignment.title, courseName: assignment.course, dueDate: date)
            writer.insert(homework)
            rows.append(homework)
        }
        try Task.checkCancellation()
        do {
            if writer.hasChanges { try save(writer) }
            return (writer, rows.sorted { $0.dueDate < $1.dueDate })
        } catch {
            writer.rollback()
            throw error
        }
    }
}

@MainActor
@Observable
final class BlackboardHomeworkRefresh {
    static let shared = BlackboardHomeworkRefresh(preferences: .standard)
    private static let pendingKey = "dev.tiankaima.Life-USTC.blackboardAwaitingRefresh"
    private let preferences: UserDefaults?
    private var activeRequest: UUID?
    private var authenticating: UUID?
    private var latest: (context: ModelContext, rows: [Homework])?
    private(set) var awaitingRefresh: Bool

    init(preferences: UserDefaults? = nil) {
        self.preferences = preferences
        awaitingRefresh = preferences?.bool(forKey: Self.pendingKey) ?? false
    }

    func invalidate(preservingCASWait: Bool = false) {
        if !preservingCASWait || authenticating != activeRequest { activeRequest = nil }
        latest = nil
        awaitingRefresh = true
        preferences?.set(true, forKey: Self.pendingKey)
    }

    func visibleAssignments(in container: ModelContainer, cached: [Homework]) -> [Homework] {
        guard !awaitingRefresh else { return [] }
        // The main query can still contain the previous sign-in’s rows after
        // the private writer commits, including after a confirmed empty read.
        if let latest, latest.context.container === container { return latest.rows }
        guard cached.allSatisfy({ $0.modelContext?.container === container }) else { return [] }
        return cached
    }

    func run(
        in context: ModelContext,
        isCurrent: () -> Bool,
        authenticate: () async throws -> Bool,
        fetch: () async throws -> [USTCBlackboardSelectedCalendarEvent],
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) async throws {
        guard !Task.isCancelled, isCurrent() else { throw CancellationError() }
        let request = UUID()
        activeRequest = request
        authenticating = request
        defer {
            if activeRequest == request { activeRequest = nil }
            if authenticating == request { authenticating = nil }
        }
        func validate() throws {
            guard !Task.isCancelled, activeRequest == request, isCurrent() else { throw CancellationError() }
        }

        let events: [USTCBlackboardSelectedCalendarEvent]
        do {
            let authenticated = try await authenticate()
            try validate()
            authenticating = nil
            guard authenticated else { throw BaseError.runtimeError("Blackboard sign-in failed") }
            events = try await fetch()
        } catch {
            try validate()
            throw error
        }
        try validate()
        latest = try USTCSchool.replaceHomework(with: events, in: context, save: save)
        awaitingRefresh = false
        preferences?.removeObject(forKey: Self.pendingKey)
    }
}
