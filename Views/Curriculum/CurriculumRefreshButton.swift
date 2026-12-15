import SwiftUI

@MainActor
@Observable
final class CurriculumRefresh {
    enum Outcome { case refreshed, skipped, failed }

    private(set) var isRefreshing = false

    func run(_ update: @MainActor () async throws -> Void = { try await Curriculum.update() }) async -> Outcome {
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

struct CurriculumRefreshButton: View {
    let refresh: CurriculumRefresh
    @State private var showFailure = false
    @State private var request: Task<Void, Never>?

    var body: some View {
        Button(action: update) {
            if refresh.isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
        }
        .accessibilityLabel("Refresh")
        .disabled(refresh.isRefreshing)
        .onDisappear { request?.cancel() }
        .alert("The cached timetable could not be refreshed.", isPresented: $showFailure) {
            Button("Retry", action: update)
            Button("Cancel", role: .cancel) {}
        }
    }

    private func update() {
        guard request == nil else { return }
        request = Task {
            defer { request = nil }
            let result = await refresh.run()
            if result == .failed && !Task.isCancelled { showFailure = true }
        }
    }
}
