import Foundation
import Observation
import SwiftData

extension USTCSchool {
    @MainActor
    static func updateScore() async throws {
        guard !SwiftDataStack.isPresentingDemo else { return }
        @LoginClient(.ustcAAS) var ustcAASClient: USTCAASClient
        let container = SwiftDataStack.modelContainer
        let revision = ServerClient.shared.sessionRevision
        try await USTCScoreRefresh.shared.run(
            in: container,
            isCurrent: {
                !SwiftDataStack.isPresentingDemo && SwiftDataStack.modelContainer === container
                    && ServerClient.shared.sessionRevision == revision
            },
            authenticate: { try await _ustcAASClient.requireLogin() },
            fetch: { try await USTCAASService().fetchScores() }
        )
    }
}

@MainActor
@Observable
final class USTCScoreRefresh {
    static let shared = USTCScoreRefresh()
    private static let pendingKey = "dev.tiankaima.Life-USTC.gradesAwaitingRefresh"
    private let preferences: UserDefaults
    private var activeRequest: UUID?
    private var authenticating: UUID?
    private var latest: (context: ModelContext, sheet: ScoreSheet)?
    private(set) var awaitingRefresh: Bool
    private(set) var session = UUID()

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        awaitingRefresh = preferences.bool(forKey: Self.pendingKey)
    }

    func invalidate(preservingCASWait: Bool = false) {
        if !preservingCASWait || authenticating != activeRequest { activeRequest = nil }
        session = UUID()
        latest = nil
        // A different sign-in must never reveal the previous grades, even
        // after restarting or if the subsequent fetch fails.
        awaitingRefresh = true
        preferences.set(true, forKey: Self.pendingKey)
    }

    func visibleSheet(in container: ModelContainer, cached: ScoreSheet?) -> ScoreSheet? {
        guard !awaitingRefresh else { return nil }
        // The query in the main context can still hold the previous owner's
        // values immediately after the isolated transaction commits.
        if let latest, latest.context.container === container { return latest.sheet }
        guard cached?.modelContext?.container === container else { return nil }
        return cached
    }

    func run(
        in container: ModelContainer,
        isCurrent: () -> Bool,
        authenticate: () async throws -> Bool,
        fetch: () async throws -> USTCScoreSnapshot,
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) async throws {
        guard !Task.isCancelled, isCurrent() else { throw CancellationError() }
        let request = UUID()
        activeRequest = request
        authenticating = request
        defer {
            if authenticating == request { authenticating = nil }
            if activeRequest == request { activeRequest = nil }
        }
        func validate() throws {
            guard !Task.isCancelled, activeRequest == request, isCurrent() else { throw CancellationError() }
        }

        let authenticated = try await authenticate()
        try validate()
        authenticating = nil
        guard authenticated else { throw USTCServiceError.notAuthenticated }
        let snapshot = try await fetch()
        try validate()
        guard let terms = snapshot.confirmedTerms else { throw URLError(.cannotParseResponse) }

        // One isolated transaction leaves any unsaved edits in the app's context alone.
        let writer = ModelContext(container)
        writer.autosaveEnabled = false
        do {
            let sheet = try replace(snapshot, terms: terms, in: writer)
            try validate()
            try save(writer)
            latest = (writer, sheet)
            awaitingRefresh = false
            preferences.removeObject(forKey: Self.pendingKey)
        } catch {
            writer.rollback()
            throw error
        }
    }

    private func replace(_ snapshot: USTCScoreSnapshot, terms: Set<String>, in writer: ModelContext) throws -> ScoreSheet {
        let report = snapshot.report
        let sheet: ScoreSheet
        if let existing = try writer.fetch(FetchDescriptor<ScoreSheet>()).first(where: { $0.uniqueID == 0 }) {
            sheet = existing
        } else {
            sheet = ScoreSheet()
            writer.insert(sheet)
        }

        // A successful all-terms response may explicitly empty the sheet
        // or an identified term. Missing terms are ambiguous on the same account.
        if !awaitingRefresh, !terms.isEmpty, sheet.entries.contains(where: { !terms.contains($0.semesterID) }) {
            throw URLError(.cannotParseResponse)
        }
        var previous = [String: ScoreEntry]()
        for entry in try writer.fetch(FetchDescriptor<ScoreEntry>()) {
            guard previous.updateValue(entry, forKey: entry.lessonCode) == nil else {
                throw URLError(.cannotParseResponse)
            }
        }
        for item in report.entries {
            if let entry = previous.removeValue(forKey: item.lessonCode) {
                guard entry.scoreSheet === sheet else { throw URLError(.cannotParseResponse) }
                entry.courseName = item.courseName
                entry.courseCode = item.courseCode
                entry.semesterID = item.semesterID
                entry.semesterName = item.semesterName
                entry.credit = item.credits
                entry.gpa = item.gradePoint
                entry.score = item.score
            } else {
                let entry = ScoreEntry(
                    courseName: item.courseName, courseCode: item.courseCode, lessonCode: item.lessonCode,
                    semesterID: item.semesterID, semesterName: item.semesterName,
                    credit: item.credits, gpa: item.gradePoint, score: item.score
                )
                writer.insert(entry)
                entry.scoreSheet = sheet
            }
        }
        for entry in previous.values where entry.scoreSheet === sheet {
            entry.scoreSheet = nil
            writer.delete(entry)
        }
        sheet.gpa = report.gpa ?? 0
        sheet.majorName = report.majorName ?? ""
        sheet.majorRank = report.majorRank ?? 0
        sheet.majorStdCount = report.majorStdCount ?? 0
        return sheet
    }
}
