import XCTest
@testable import Life_USTC

final class CurriculumRefreshTests: XCTestCase {
    @MainActor
    func testListAndGridShareOneRefreshAndPermitRetryAfterFailure() async {
        let refresh = LocalLearningRefresh()
        var attempts = 0
        let first = await refresh.run {
            attempts += 1
            XCTAssertTrue(refresh.isRefreshing)
            let other = await refresh.run { attempts += 1 }
            XCTAssertEqual(other, .skipped)
            XCTAssertTrue(refresh.isRefreshing)
            throw URLError(.timedOut)
        }
        XCTAssertEqual(first, .failed)
        XCTAssertFalse(refresh.isRefreshing)
        XCTAssertEqual(attempts, 1)
        let retry = await refresh.run { attempts += 1 }
        XCTAssertEqual(retry, .refreshed)
        XCTAssertFalse(refresh.isRefreshing)
        XCTAssertEqual(attempts, 2)
    }

    @MainActor
    func testCancellationDoesNotOfferARefreshRetry() async {
        let refresh = LocalLearningRefresh()
        let sessionChange = await refresh.run { throw CancellationError() }
        let cancelledRequest = await refresh.run { throw URLError(.cancelled) }
        let dismissed = await Task { @MainActor in
            await refresh.run {
                withUnsafeCurrentTask { $0?.cancel() }
                throw URLError(.timedOut)
            }
        }.value
        XCTAssertEqual(sessionChange, .skipped)
        XCTAssertEqual(cancelledRequest, .skipped)
        XCTAssertEqual(dismissed, .skipped)
        XCTAssertFalse(refresh.isRefreshing)
    }
}
