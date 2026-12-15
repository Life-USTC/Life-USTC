import Foundation
import Observation

@MainActor @Observable
final class ServerCampusWeatherModel {
    var location = ServerWeatherLocation.main {
        didSet {
            guard location != oldValue else { return }
            activeRequest = nil
            error = nil
        }
    }

    private var activeRequest: UUID?
    private var lastSnapshot: ServerWeatherSnapshot?
    private(set) var error: String?

    var isLoading: Bool { activeRequest != nil }
    var snapshot: ServerWeatherSnapshot? {
        lastSnapshot?.location.key == location ? lastSnapshot : nil
    }

    func load(
        fetch: @MainActor (ServerWeatherLocation) async throws -> ServerWeatherSnapshot = ServerClient.shared.fetchWeather
    ) async {
        guard !Task.isCancelled else { return }
        let id = UUID()
        activeRequest = id
        error = nil
        defer { if activeRequest == id { activeRequest = nil } }

        do {
            let value = try await fetch(location)
            guard activeRequest == id, !Task.isCancelled else { return }
            guard value.location.key == location else { throw URLError(.cannotParseResponse) }
            lastSnapshot = value
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            guard activeRequest == id, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}
