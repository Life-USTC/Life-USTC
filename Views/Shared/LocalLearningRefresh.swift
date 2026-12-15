import Foundation
import Observation

@MainActor
@Observable
final class LocalLearningRefresh {
    enum Outcome { case refreshed, skipped, failed }

    private(set) var isRefreshing = false

    func run(_ update: @MainActor () async throws -> Void) async -> Outcome {
        guard !isRefreshing, !Task.isCancelled else { return .skipped }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            try await update()
            return Task.isCancelled ? .skipped : .refreshed
        } catch is CancellationError {
            return .skipped
        } catch let error as URLError where error.code == .cancelled {
            return .skipped
        } catch {
            return Task.isCancelled ? .skipped : .failed
        }
    }
}
