import Foundation

/// The hidden browser and the manual fallback share one completion.
@MainActor
final class USTCCASLoginAttempt {
    struct PresentationUnavailable: LocalizedError {
        var errorDescription: String? {
            NSLocalizedString("Couldn’t open university sign-in. Please try again.", comment: "")
        }
    }

    private struct Active {
        let id: UUID
        let result: CheckedContinuation<Bool, Error>
        let fallback: Task<Void, Never>
        let close: @MainActor () -> Void
    }

    private var active: Active?
    var id: UUID? { active?.id }

    nonisolated init() {}

    func start(
        background: (UUID) -> Void,
        present: @escaping @MainActor (UUID) -> Bool,
        close: @escaping @MainActor () -> Void,
        wait: @escaping @MainActor () async throws -> Void = { try await Task.sleep(for: .seconds(10)) }
    ) async throws -> Bool {
        guard active == nil else { throw CancellationError() }
        let id = UUID()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { result in
                let fallback = Task { [weak self] in
                    do {
                        try await wait()
                    } catch {
                        self?.finish(id, with: .failure(error))
                        return
                    }
                    guard self?.id == id else { return }
                    if !present(id) { self?.finish(id, with: .failure(PresentationUnavailable())) }
                }
                active = Active(id: id, result: result, fallback: fallback, close: close)
                background(id)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(id, with: .failure(CancellationError())) }
        }
    }

    func cancel() {
        if let id { finish(id, with: .failure(CancellationError())) }
    }

    func finish(_ id: UUID, with result: Result<Bool, Error>) {
        guard let current = active, current.id == id else { return }
        active = nil
        current.fallback.cancel()
        current.close()
        current.result.resume(with: result)
    }
}
