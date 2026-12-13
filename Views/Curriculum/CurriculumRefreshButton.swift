import SwiftUI

struct CurriculumRefreshButton: View {
    let refresh: LocalLearningRefresh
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
            let result = await refresh.run(Curriculum.update)
            if result == .failed && !Task.isCancelled { showFailure = true }
        }
    }
}
