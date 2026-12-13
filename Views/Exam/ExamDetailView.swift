import SwiftData
import SwiftUI

struct ExamDetailView: View {
    @AppStorage(ExamOrder.preferenceKey, store: .appGroup) private var showLast: [String] = []
    @Query private var exams: [Exam]
    @State private var isRefreshing = false
    @State private var refreshError: String?
    @State private var refreshID = 0

    var body: some View {
        TimelineView(.everyMinute) { context in
            List {
                if let refreshError {
                    ListLoadErrorRow(message: refreshError, isLoading: isRefreshing) { await refresh() }
                }
                Section {
                    if exams.isEmpty && !isRefreshing && refreshError == nil {
                        ContentUnavailableView("No Exams", systemImage: "calendar.badge.checkmark")
                    } else {
                        ForEach(exams.staged(at: context.date, showLast: showLast)) { exam in
                            ExamCardView(exam: exam, date: context.date)
                        }
                    }
                } footer: {
                    Text("disclaimer")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Exams")
        .accountToolbar()
        .task(id: refreshID) { await refresh() }
        .refreshable { await refresh() }
        .overlay { if isRefreshing && exams.isEmpty { ProgressView() } }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    Task {
                        try? await CalendarSaveHelper.saveExams()
                    }
                } label: {
                    Label("Save to Calendar", systemImage: "calendar.badge.plus")
                }
                .disabled(isRefreshing)

                Button {
                    refreshID += 1
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(isRefreshing)
            }
        }
    }

    @MainActor
    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        refreshError = nil
        defer { isRefreshing = false }
        do {
            try await Exam.update()
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            refreshError = error.localizedDescription
        }
    }
}
