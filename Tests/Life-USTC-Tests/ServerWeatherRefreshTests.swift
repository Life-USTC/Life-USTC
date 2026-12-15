import XCTest
@testable import Life_USTC

final class ServerWeatherRefreshTests: XCTestCase {
    @MainActor
    func testLateForecastAndFailureCannotReplaceTheNewestReading() async throws {
        let model = ServerCampusWeatherModel()
        let oldest = try await startRead(model)
        let older = try await startRead(model)
        await model.load { _ in self.snapshot(22) }
        XCTAssertFalse(model.isLoading)

        oldest.response.resume(returning: snapshot(16))
        older.response.resume(throwing: URLError(.timedOut))
        await oldest.task.value
        await older.task.value
        XCTAssertEqual(model.snapshot?.current.temperature, 22)
        XCTAssertNil(model.error)
        XCTAssertFalse(model.isLoading)
    }

    @MainActor
    func testOnlyTheActiveReadCanStopLoadingAndFailurePreservesCachedWeather() async throws {
        let model = ServerCampusWeatherModel()
        await model.load { _ in self.snapshot(22) }
        let oldest = try await startRead(model)
        let older = try await startRead(model)
        let newer = try await startRead(model)
        oldest.response.resume(returning: snapshot(16))
        await oldest.task.value
        XCTAssertTrue(model.isLoading)
        XCTAssertEqual(model.snapshot?.current.temperature, 22)
        older.task.cancel()
        older.response.resume(returning: snapshot(17))
        await older.task.value
        XCTAssertTrue(model.isLoading)
        XCTAssertEqual(model.snapshot?.current.temperature, 22)

        newer.response.resume(throwing: URLError(.timedOut))
        await newer.task.value
        XCTAssertFalse(model.isLoading)
        XCTAssertNotNil(model.error)
        XCTAssertEqual(model.snapshot?.current.temperature, 22)
        await model.load { _ in self.snapshot(23) }
        XCTAssertEqual(model.snapshot?.current.temperature, 23)
        XCTAssertNil(model.error)
    }

    @MainActor
    func testChangingCampusesInvalidatesPendingReadsAndKeepsErrorsScoped() async throws {
        let model = ServerCampusWeatherModel()
        await model.load { _ in self.snapshot(22) }
        let pending = try await startRead(model)
        model.location = .gaoxin
        XCTAssertNil(model.snapshot)
        await model.load { _ in self.snapshot(22, location: .main) }
        XCTAssertNil(model.snapshot)
        XCTAssertNotNil(model.error)

        model.location = .main
        XCTAssertNil(model.error)
        pending.response.resume(returning: snapshot(17))
        await pending.task.value
        XCTAssertEqual(model.snapshot?.current.temperature, 22)
        model.location = .gaoxin
        await model.load { key in self.snapshot(20, location: key) }
        XCTAssertEqual(model.snapshot?.location.key, .gaoxin)
        XCTAssertEqual(model.snapshot?.current.temperature, 20)
    }

    @MainActor
    func testCancellingTheCurrentRefreshKeepsTheSnapshotWithoutAnError() async {
        let model = ServerCampusWeatherModel()
        await model.load { _ in self.snapshot(22) }
        await model.load { _ in throw CancellationError() }
        XCTAssertNil(model.error)
        await model.load { _ in throw URLError(.cancelled) }
        XCTAssertNil(model.error)
        XCTAssertFalse(model.isLoading)
        XCTAssertEqual(model.snapshot?.current.temperature, 22)
    }

    @MainActor
    private func startRead(_ model: ServerCampusWeatherModel) async throws
        -> (task: Task<Void, Never>, response: CheckedContinuation<ServerWeatherSnapshot, Error>) {
        let started = expectation(description: "Weather request started")
        let expected = model.location
        var response: CheckedContinuation<ServerWeatherSnapshot, Error>?
        let task = Task {
            await model.load { location in
                XCTAssertEqual(location, expected)
                return try await withCheckedThrowingContinuation {
                    response = $0
                    started.fulfill()
                }
            }
        }
        await fulfillment(of: [started], timeout: 2)
        return (task, try XCTUnwrap(response))
    }

    private func snapshot(_ temperature: Double, location: ServerWeatherLocation = .main) -> ServerWeatherSnapshot {
        .init(location: .init(key: location, name: location.rawValue, adcode: "340100"),
              fetchedAt: Date(timeIntervalSince1970: 0), providers: ["amap"],
              current: .init(source: "amap", observedAt: nil, temperature: temperature,
                             feelsLike: nil, humidity: nil, windDirection: nil, windSpeed: nil,
                             pressure: nil, visibility: nil, condition: .init(text: "晴", icon: "wmo-0")),
              hourly: [], daily: [], alerts: [])
    }
}
