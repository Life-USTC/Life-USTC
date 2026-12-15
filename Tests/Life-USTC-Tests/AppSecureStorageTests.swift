import XCTest
@testable import Life_USTC

final class AppSecureStorageTests: XCTestCase {
    @MainActor
    private final class Fixture {
        enum Failure: Error { case unavailable }
        var fields = ["passportUsername": "first", "passportPassword": "second"]
        var reads: [String] = []
        var writes: [String] = []
        var blockedKey: String?
        var interruptedWrite: Int?
        var duringAccess: (() -> Void)?

        func storage() -> AppSecureStorage {
            AppSecureStorage(read: { key in
                self.reads.append(key)
                self.duringAccess?()
                if self.blockedKey == key { throw Failure.unavailable }
                return self.fields[key]
            }, write: { key, value in
                self.writes.append(key)
                self.duringAccess?()
                if self.writes.count == self.interruptedWrite { throw Failure.unavailable }
                self.fields[key] = value
            })
        }
    }

    @MainActor
    func testTemporaryFailureLeavesStoredValueIntactAndNextReadCanRecover() async {
        let fixture = Fixture()
        let storage = fixture.storage()
        fixture.blockedKey = "passportPassword"
        let missing = storage.universityLogin()
        XCTAssertEqual(missing.username, "first")
        XCTAssertTrue(missing.password.isEmpty)
        fixture.blockedKey = nil
        XCTAssertEqual(storage.universityLogin().password, "second")
        XCTAssertTrue(fixture.writes.isEmpty)
    }

    @MainActor
    func testMissingValueDoesNotCreateAnEmptyEntry() async {
        let fixture = Fixture()
        fixture.fields.removeAll()
        let storage = fixture.storage()
        let missing = storage.universityLogin()
        XCTAssertTrue(missing.username.isEmpty && missing.password.isEmpty)
        XCTAssertThrowsError(try storage.saveUniversityLogin(username: "entered", password: ""))
        XCTAssertThrowsError(try storage.saveUniversityLogin(username: "", password: "entered"))
        XCTAssertTrue(fixture.writes.isEmpty)
    }

    @MainActor
    func testExplicitInputIsSavedOnceAfterAnUnavailableRead() async throws {
        let fixture = Fixture()
        let storage = fixture.storage()
        fixture.blockedKey = "passportUsername"
        XCTAssertTrue(storage.universityLogin().username.isEmpty)
        fixture.blockedKey = nil
        try storage.saveUniversityLogin(username: "third", password: "fourth")
        let entered = storage.universityLogin()
        XCTAssertEqual(entered.username, "third")
        XCTAssertEqual(entered.password, "fourth")
        XCTAssertEqual(fixture.writes, [
            "passportSaveInProgress", "passportUsername", "passportPassword", "passportSaveInProgress"
        ])
        XCTAssertNil(fixture.fields["passportSaveInProgress"])
    }

    @MainActor
    func testBlockedOrUnrecognizedMarkerSuppressesBothReads() async {
        let fixture = Fixture()
        let storage = fixture.storage()
        fixture.blockedKey = "passportSaveInProgress"
        let blocked = storage.universityLogin()
        XCTAssertTrue(blocked.username.isEmpty && blocked.password.isEmpty)
        fixture.blockedKey = nil
        fixture.fields["passportSaveInProgress"] = "unrecognized"
        let pending = storage.universityLogin()
        XCTAssertTrue(pending.username.isEmpty && pending.password.isEmpty)
        XCTAssertEqual(fixture.reads, ["passportSaveInProgress", "passportSaveInProgress"])
        XCTAssertTrue(fixture.writes.isEmpty)
    }

    @MainActor
    func testEachInterruptedWriteIsRecoverableAfterReopeningStorage() async throws {
        for step in 1...4 {
            let fixture = Fixture()
            fixture.interruptedWrite = step
            XCTAssertThrowsError(try fixture.storage().saveUniversityLogin(username: "third", password: "fourth")) {
                XCTAssertTrue($0 is AppSecureStorage.SaveFailure)
            }
            XCTAssertEqual(fixture.writes.count, step)

            let reopened = fixture.storage()
            let prior = reopened.universityLogin()
            if step == 1 {
                XCTAssertEqual(prior.username, "first")
                XCTAssertEqual(prior.password, "second")
            } else {
                XCTAssertTrue(prior.username.isEmpty && prior.password.isEmpty)
                XCTAssertEqual(fixture.reads, ["passportSaveInProgress"])
            }

            fixture.interruptedWrite = nil
            try reopened.saveUniversityLogin(username: "fifth", password: "sixth")
            let retried = fixture.storage().universityLogin()
            XCTAssertEqual(retried.username, "fifth")
            XCTAssertEqual(retried.password, "sixth")
            XCTAssertNil(fixture.fields["passportSaveInProgress"])
        }
    }

    @MainActor
    func testReentrantReadsAndWritesCannotUseAnUnfinishedPair() async throws {
        let fixture = Fixture()
        let storage = fixture.storage()
        defer { fixture.duringAccess = nil }
        var attempts = 0
        fixture.duringAccess = {
            attempts += 1
            let nested = storage.universityLogin()
            XCTAssertTrue(nested.username.isEmpty && nested.password.isEmpty)
            do {
                try storage.saveUniversityLogin(username: "fifth", password: "sixth")
                XCTFail("Nested save succeeded")
            } catch {
                XCTAssertTrue(error is AppSecureStorage.SaveFailure)
            }
        }
        try storage.saveUniversityLogin(username: "third", password: "fourth")
        let fields = storage.universityLogin()
        XCTAssertEqual(attempts, 7)
        XCTAssertEqual(fields.username, "third")
        XCTAssertEqual(fields.password, "fourth")
        XCTAssertEqual(fixture.writes.count, 4)
    }

    @MainActor
    func testConcurrentSavesAndReadsOnlyObserveCompletePairs() async throws {
        let fixture = Fixture()
        let storage = fixture.storage()
        var tasks: [Task<Void, Error>] = []
        for i in 0..<12 {
            tasks.append(Task {
                try storage.saveUniversityLogin(username: "a\(i)", password: "b\(i)")
            })
            tasks.append(Task {
                let fields = storage.universityLogin()
                if fields.username == "first" {
                    XCTAssertEqual(fields.password, "second")
                } else {
                    XCTAssertEqual(fields.password, "b" + fields.username.dropFirst())
                }
            })
        }
        for task in tasks { try await task.value }
        XCTAssertEqual(fixture.writes.count, 48)
        XCTAssertNil(fixture.fields["passportSaveInProgress"])
    }
}
