import Foundation
import SwiftData
import XCTest
@testable import Life_USTC

final class USTCScoreImportTests: XCTestCase {
    private let replacement = #"""
    {
        "overview": {"gpa": 3.5},
        "stdGradeRank": {"majorName": "Mathematics", "majorRank": 2, "majorStdCount": 50},
        "semesters": [
            {"semester": {"id": "9"}, "scores": []},
            {"scores": [
                {"courseNameCh":"Calculus","courseCode":"MATH","lessonCode":"MATH.01",
                 "semesterAssoc":301,"semesterCh":"Spring","credits":"3.0","gp":"4.0","scoreCh":95},
                {"courseNameCh":"Seminar","lessonCode":"PASS.01","semesterAssoc":"301",
                 "semesterCh":"Spring","credits":null,"gp":null,"scoreCh":"通过"}
            ]}
        ]
    }
    """#
    private let oneTerm = #"""
    {"semesters":[{"scores":[{"courseNameCh":"History","lessonCode":"H.01","semesterAssoc":301,"gp":0,"scoreCh":"60"}]}]}
    """#

    @MainActor
    func testGradesUpdateInPlaceInsertAndRemoveAnExplicitlyEmptyTermInOneSave() async throws {
        let store = try makeStore()
        let original = try XCTUnwrap(store.cached.entries.first { $0.lessonCode == "MATH.01" }).persistentModelID
        var saves = 0
        try await store.refresh.run(
            in: store.container, isCurrent: { true }, authenticate: { true },
            fetch: { try USTCScoreSnapshot(Data(self.replacement.utf8)) },
            save: { writer in
                saves += 1
                XCTAssertFalse(writer.autosaveEnabled)
                try writer.save()
            }
        )
        XCTAssertEqual(saves, 1)
        let reader = ModelContext(store.container)
        let fresh = try store.report(in: reader)
        let visible = try XCTUnwrap(store.refresh.visibleSheet(in: store.container, cached: store.cached))
        for sheet in [fresh, visible] {
            XCTAssertEqual(sheet.gpa, 3.5)
            XCTAssertEqual(sheet.majorName, "Mathematics")
            XCTAssertEqual(sheet.majorRank, 2)
            XCTAssertEqual(sheet.majorStdCount, 50)
            XCTAssertEqual(sheet.additionalMessage, "Local note")
            XCTAssertEqual(sheet.entries.map(\.lessonCode).sorted(), ["MATH.01", "PASS.01"])
            let math = try XCTUnwrap(sheet.entries.first { $0.lessonCode == "MATH.01" })
            XCTAssertEqual(math.persistentModelID, original)
            XCTAssertEqual(math.courseName, "Calculus")
            XCTAssertEqual(math.courseCode, "MATH")
            XCTAssertEqual(math.credit, 3)
            XCTAssertEqual(math.score, "95")
            XCTAssertEqual(math.gpa, 4)
            let seminar = try XCTUnwrap(sheet.entries.first { $0.lessonCode == "PASS.01" })
            XCTAssertEqual(seminar.score, "通过")
            XCTAssertNil(seminar.gpa)
        }
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<ScoreEntry>()), 3)
        XCTAssertFalse(store.context.hasChanges)
    }

    @MainActor
    func testTermOrderNamesAndEqualGradesStayStableWhenRowsArriveInReverseOrder() throws {
        let sheet = ScoreSheet()
        func grade(_ code: String, _ term: String, _ name: String, _ gp: Double? = 4) -> ScoreEntry {
            ScoreEntry(
                courseName: code, courseCode: code, lessonCode: code, semesterID: term,
                semesterName: name, credit: 1, gpa: gp, score: "95"
            )
        }
        let entries = [
            grade("Z", "301", "Spring"), grade("A", "301", "  "), grade("B", "301", "Spring", 3),
            grade("Nine", "9", "Spring"), grade("Older", "8", ""), grade("Unknown", "old", "Old term"),
            grade("No ID", "", "Archived"), grade("Unnamed", "", "  ")
        ]
        for order in [entries, Array(entries.reversed())] {
            sheet.entries = order
            let terms = sheet.terms(sortByGPA: true)
            XCTAssertEqual(terms.count, 6)
            XCTAssertEqual(terms.prefix(3).map(\.id.number), [301, 9, 8])
            XCTAssertEqual(terms.dropFirst(3).map(\.id.number), [0, 0, 0])
            XCTAssertEqual(terms.first?.name, "Spring (301)")
            XCTAssertEqual(terms.dropFirst().first?.name, "Spring (9)")
            XCTAssertEqual(Set(terms.map(\.id)).count, terms.count)
            XCTAssertTrue(terms.allSatisfy { !$0.name.isEmpty })
            XCTAssertEqual(terms.flatMap(\.entries).map(\.lessonCode).sorted(), entries.map(\.lessonCode).sorted())
            XCTAssertEqual(terms.first?.entries.map(\.lessonCode), ["A", "Z", "B"])
            let byCode = sheet.terms(sortByGPA: false)
            XCTAssertEqual(terms.map(\.id), byCode.map(\.id))
            XCTAssertEqual(byCode.first?.entries.map(\.lessonCode), ["A", "B", "Z"])
        }
    }

    @MainActor
    func testConfirmedEmptySheetOnlyClearsTheUniversityRows() async throws {
        let store = try makeStore()
        try await store.apply(#"{"overview":{"gpa":0},"semesters":[]}"#)
        let reader = ModelContext(store.container)
        let report = try store.report(in: reader)
        XCTAssertTrue(report.entries.isEmpty)
        XCTAssertEqual(report.gpa, 0)
        XCTAssertEqual(report.majorRank, 0)
        XCTAssertEqual(report.additionalMessage, "Local note")
        XCTAssertEqual(try reader.fetch(FetchDescriptor<ScoreEntry>()).map(\.lessonCode), ["OTHER.01"])
        XCTAssertEqual(try reader.fetchCount(FetchDescriptor<ScoreSheet>()), 2)
    }

    @MainActor
    func testErrorsAmbiguousEmptiesAndMalformedRowsDoNotBecomeReplacementReports() async throws {
        let store = try makeStore()
        let invalid = [
            "{}", "[]", #"{"semesters":null}"#, #"{"error":"upstream","semesters":[]}"#,
            #"{"success":false,"semesters":[]}"#, #"{"hasMore":true,"semesters":[]}"#,
            #"{"status":503,"semesters":[]}"#, #"{"partial":true,"semesters":[]}"#,
            #"{"overview":{"gpa":3.5},"semesters":[]}"#, #"{"stdGradeRank":{"error":"aborted"},"semesters":[]}"#,
            #"{"overview":{"passedCredits":3},"semesters":[]}"#, #"{"stdGradeRank":{"majorRank":"1"},"semesters":[]}"#,
            #"{"semesters":[{"scores":[]}]}"#, #"{"semesters":[{"id":9,"scores":[]},{}]}"#,
            #"{"semesters":[{"semester":{"id":true},"scores":[]}]}"#,
            #"{"semesters":[{"id":9,"scores":[]},{"id":9,"scores":[]}]}"#,
            #"{"semesters":[{"id":9,"scores":[]},{"id":301,"error":"partial","scores":[]}]}"#,
            replacement.replacingOccurrences(of: "MATH.01", with: "PASS.01"),
            replacement.replacingOccurrences(of: "MATH.01", with: "  "),
            replacement.replacingOccurrences(of: #""semesterAssoc":301"#, with: #""semesterAssoc":false"#),
            replacement.replacingOccurrences(of: #""semesterAssoc":301"#, with: #""semesterAssoc":302"#),
            replacement.replacingOccurrences(of: #""semesterAssoc":301"#, with: #""semesterAssoc":0"#),
            replacement.replacingOccurrences(of: #""scoreCh":95"#, with: #""scoreCh":{}"#),
            replacement.replacingOccurrences(of: #""gp":null,"scoreCh":"通过""#, with: #""partial":true"#)
        ]
        for json in invalid {
            let snapshot = try USTCScoreSnapshot(Data(json.utf8))
            XCTAssertNil(snapshot.confirmedTerms, json)
            do {
                try await store.apply(json)
                XCTFail("Accepted an incomplete report")
            } catch let error as URLError {
                XCTAssertEqual(error.code, .cannotParseResponse)
            }
        }
        try store.assertOriginal()
        XCTAssertTrue(store.refresh.visibleSheet(in: store.container, cached: store.cached) === store.cached)
    }

    @MainActor
    func testOmittedOldTermAndUnrelatedLessonCollisionKeepPriorReportUntilRetry() async throws {
        let store = try makeStore()
        for json in [oneTerm, replacement.replacingOccurrences(of: "PASS.01", with: "OTHER.01")] {
            XCTAssertNotNil(try USTCScoreSnapshot(Data(json.utf8)).confirmedTerms)
            do {
                try await store.apply(json)
                XCTFail("Missing or conflicting data must not replace cached terms")
            } catch let error as URLError {
                XCTAssertEqual(error.code, .cannotParseResponse)
            }
            try store.assertOriginal()
        }
        try await store.apply(replacement)
        XCTAssertEqual(try store.report(in: ModelContext(store.container)).gpa, 3.5)
    }

    @MainActor
    func testPartialSingleCourseResultsKeepBothGradesUntilAnUnflaggedCorrection() async throws {
        let store = try makeStore()
        try await store.apply(replacement)
        for partial in [
            oneTerm.replacingOccurrences(of: #""semesters":"#, with: #""partial":true,"semesters":"#),
            oneTerm.replacingOccurrences(of: #""scores":"#, with: #""hasMore":true,"scores":"#),
            oneTerm.replacingOccurrences(of: #""scores":"#, with: #""status":206,"scores":"#),
            oneTerm.replacingOccurrences(of: #""gp":0"#, with: #""complete":false,"gp":0"#),
            oneTerm.replacingOccurrences(of: #""gp":0"#, with: #""gp":{}"#)
        ] {
            do {
                try await store.apply(partial)
                XCTFail("A partial response replaced a complete term")
            } catch let error as URLError {
                XCTAssertEqual(error.code, .cannotParseResponse)
            }
            let reader = ModelContext(store.container)
            let saved = try store.report(in: reader)
            XCTAssertEqual(saved.entries.map(\.lessonCode).sorted(), ["MATH.01", "PASS.01"])
            XCTAssertEqual(saved.gpa, 3.5)
        }
        try await store.apply(oneTerm)
        let reader = ModelContext(store.container)
        XCTAssertEqual(try store.report(in: reader).entries.map(\.lessonCode), ["H.01"])
    }

    @MainActor
    func testSaveFailureRollsBackOnlyIsolatedGradeEdits() async throws {
        let store = try makeStore()
        store.cached.additionalMessage = "Unsaved"
        var writer: ModelContext?
        do {
            try await store.refresh.run(
                in: store.container, isCurrent: { true }, authenticate: { true },
                fetch: { try USTCScoreSnapshot(Data(self.replacement.utf8)) },
                save: { context in
                    XCTAssertTrue(context.hasChanges)
                    writer = context
                    throw URLError(.cannotWriteToFile)
                }
            )
            XCTFail("Save error not propagated")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotWriteToFile)
        }
        XCTAssertFalse(try XCTUnwrap(writer).hasChanges)
        XCTAssertTrue(store.context.hasChanges)
        XCTAssertEqual(store.cached.additionalMessage, "Unsaved")
        try store.assertOriginal()
    }

    @MainActor
    func testRejectedGradeResponseAndFailedSignInDoNotChangeGrades() async throws {
        let store = try makeStore()
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let service = USTCAASService(session: MockURLProtocol.mockSession())
        for (allowed, status) in [(false, 200), (true, 206), (true, 503)] {
            MockURLProtocol.stubData(Data(replacement.utf8), statusCode: status)
            do {
                try await store.refresh.run(
                    in: store.container, isCurrent: { true }, authenticate: { allowed },
                    fetch: { try await service.fetchScores() }
                )
                XCTFail("Unsuccessful refresh was accepted")
            } catch USTCServiceError.notAuthenticated {
                XCTAssertFalse(allowed)
            } catch {
                XCTAssertTrue(allowed)
            }
        }
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)
        XCTAssertEqual(MockURLProtocol.capturedRequests.first?.url?.host, "jw.ustc.edu.cn")
        try store.assertOriginal()
    }

    @MainActor
    func testCancellationAndStoreChangesAtEachSuspensionStopImporting() async throws {
        let store = try makeStore()
        let snapshot = try USTCScoreSnapshot(Data(replacement.utf8))
        for stage in 0...2 {
            let operation = Task { @MainActor in
                var current = true
                try await store.refresh.run(
                    in: store.container, isCurrent: { current },
                    authenticate: {
                        if stage == 0 { current = false }
                        return true
                    },
                    fetch: {
                        XCTAssertNotEqual(stage, 0)
                        if stage == 1 { current = false }
                        if stage == 2 { withUnsafeCurrentTask { $0?.cancel() } }
                        return snapshot
                    },
                    save: { _ in XCTFail("Stale write") }
                )
            }
            do {
                try await operation.value
                XCTFail("Expected cancellation")
            } catch is CancellationError {}
        }
        try store.assertOriginal()
    }

    @MainActor
    func testOlderCompletionCannotOverwriteNewerGradeReport() async throws {
        let store = try makeStore()
        do {
            try await store.refresh.run(
                in: store.container, isCurrent: { true }, authenticate: { true },
                fetch: {
                    try await store.apply(self.replacement)
                    return try USTCScoreSnapshot(Data(#"{"semesters":[]}"#.utf8))
                }
            )
            XCTFail("Expected the previous operation to stop")
        } catch is CancellationError {}
        XCTAssertEqual(try store.report(in: ModelContext(store.container)).gpa, 3.5)
    }

    @MainActor
    func testAccountChooserPreservesOnlyGradeRequestsStillWaitingForCAS() async throws {
        let store = try makeStore()
        let snapshot = try USTCScoreSnapshot(Data(replacement.utf8))
        try await store.refresh.run(
            in: store.container, isCurrent: { true },
            authenticate: {
                store.refresh.invalidate(preservingCASWait: true)
                XCTAssertNil(store.refresh.visibleSheet(in: store.container, cached: store.cached))
                return true
            }, fetch: { snapshot }
        )
        XCTAssertEqual(store.refresh.visibleSheet(in: store.container, cached: store.cached)?.gpa, 3.5)
        do {
            try await store.refresh.run(
                in: store.container, isCurrent: { true }, authenticate: { true },
                fetch: {
                    store.refresh.invalidate(preservingCASWait: true)
                    return snapshot
                },
                save: { _ in XCTFail("An older request cannot authorize the previous grades") }
            )
            XCTFail("A read in progress at account selection must be discarded")
        } catch is CancellationError {}
        XCTAssertNil(store.refresh.visibleSheet(in: store.container, cached: store.cached))
    }

    @MainActor
    func testInteractiveSignInDuringAuthenticationRequiresANewRead() async throws {
        let store = try makeStore()
        do {
            try await store.refresh.run(
                in: store.container, isCurrent: { true },
                authenticate: {
                    store.refresh.invalidate()
                    return true
                },
                fetch: {
                    XCTFail("The earlier request must not read a different account")
                    throw URLError(.badServerResponse)
                }
            )
            XCTFail("The old request was accepted")
        } catch is CancellationError {}
        XCTAssertNil(store.refresh.visibleSheet(in: store.container, cached: store.cached))
        try store.assertOriginal()
        try await store.apply(oneTerm)
        XCTAssertEqual(store.refresh.visibleSheet(in: store.container, cached: store.cached)?.entries.count, 1)
    }

    @MainActor
    func testSignInHidesTheOldReportAcrossFailureAndRestartUntilFreshGradesCommit() async throws {
        let store = try makeStore()
        do {
            try await store.refresh.run(
                in: store.container, isCurrent: { true }, authenticate: { true },
                fetch: {
                    store.refresh.invalidate()
                    return try USTCScoreSnapshot(Data(self.replacement.utf8))
                }
            )
            XCTFail("The old session was accepted")
        } catch is CancellationError {}
        XCTAssertNil(store.refresh.visibleSheet(in: store.container, cached: store.cached))
        let restarted = USTCScoreRefresh(preferences: store.defaults)
        XCTAssertNil(restarted.visibleSheet(in: store.container, cached: store.cached))
        let snapshot = try USTCScoreSnapshot(Data(oneTerm.utf8))
        do {
            try await restarted.run(
                in: store.container, isCurrent: { true }, authenticate: { true },
                fetch: { snapshot }, save: { _ in throw URLError(.cannotWriteToFile) }
            )
            XCTFail("Expected save error")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotWriteToFile)
        }
        try store.assertOriginal()
        XCTAssertTrue(USTCScoreRefresh(preferences: store.defaults).awaitingRefresh)
        try await restarted.run(in: store.container, isCurrent: { true }, authenticate: { true }, fetch: { snapshot })
        let visible = try XCTUnwrap(restarted.visibleSheet(in: store.container, cached: store.cached))
        XCTAssertEqual(visible.entries.map(\.lessonCode), ["H.01"])
        XCTAssertEqual(visible.entries.first?.gpa, 0)
        XCTAssertFalse(USTCScoreRefresh(preferences: store.defaults).awaitingRefresh)
        XCTAssertNil(restarted.visibleSheet(in: try makeStore().container, cached: store.cached))
    }

    @MainActor
    private struct Store {
        let defaults: UserDefaults
        let refresh: USTCScoreRefresh
        let container: ModelContainer
        let context: ModelContext
        let cached: ScoreSheet

        func apply(_ response: String) async throws {
            try await refresh.run(
                in: container, isCurrent: { true }, authenticate: { true },
                fetch: { try USTCScoreSnapshot(Data(response.utf8)) }
            )
        }

        func report(in reader: ModelContext) throws -> ScoreSheet {
            try XCTUnwrap(reader.fetch(FetchDescriptor<ScoreSheet>()).first { $0.uniqueID == 0 })
        }

        func assertOriginal(file: StaticString = #filePath, line: UInt = #line) throws {
            let reader = ModelContext(container)
            let original = try report(in: reader)
            XCTAssertEqual(original.gpa, 2.5, file: file, line: line)
            XCTAssertEqual(original.majorName, "Original", file: file, line: line)
            XCTAssertEqual(original.additionalMessage, "Local note", file: file, line: line)
            XCTAssertEqual(original.entries.map(\.lessonCode).sorted(), ["MATH.01", "OLD.01"], file: file, line: line)
            XCTAssertEqual(try reader.fetchCount(FetchDescriptor<ScoreEntry>()), 3, file: file, line: line)
        }
    }

    @MainActor
    private func makeStore() throws -> Store {
        let suite = "grades.tests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let schema = Schema([ScoreSheet.self, ScoreEntry.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let sheet = ScoreSheet(gpa: 2.5, majorName: "Original", additionalMessage: "Local note")
        context.insert(sheet)
        let other = ScoreSheet(majorName: "Other")
        other.uniqueID = 1
        context.insert(other)
        for (code, term, owner) in [("MATH.01", "301", sheet), ("OLD.01", "9", sheet), ("OTHER.01", "301", other)] {
            let row = ScoreEntry(
                courseName: "Original", courseCode: "Code", lessonCode: code,
                semesterID: term, semesterName: "Old term", credit: 2, gpa: 3, score: "85"
            )
            context.insert(row)
            row.scoreSheet = owner
        }
        try context.save()
        return Store(
            defaults: defaults, refresh: USTCScoreRefresh(preferences: defaults),
            container: container, context: context, cached: sheet
        )
    }
}
