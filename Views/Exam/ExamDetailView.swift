import SwiftData
import SwiftUI

struct ExamDetailView: View {
    @AppStorage(ExamOrder.preferenceKey, store: .appGroup) private var showLast: [String] = []
    @Query private var exams: [Exam]
    @Environment(\.scenePhase) private var scenePhase
    @State private var date = Date.now
    @State private var isRefreshing = false
    @State private var refreshError: String?
    @State private var refreshID = 0

    var body: some View {
        List {
            if let refreshError {
                ListLoadErrorRow(message: refreshError, isLoading: isRefreshing) { await refresh() }
            }
            Section {
                if exams.isEmpty && !isRefreshing && refreshError == nil {
                    ContentUnavailableView("No Exams", systemImage: "calendar.badge.checkmark")
                } else {
                    ForEach(exams.staged(at: date, showLast: showLast)) { exam in
                        ExamCardView(exam: exam, date: date)
                    }
                }
            } footer: {
                Text("disclaimer")
                    .font(.footnote)
            }
        }
        .navigationTitle("Exams")
        .accountToolbar()
        // Keep List stable during navigation and advance its clock only while visible.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                let now = Date.now
                date = now
                guard let minute = ProductCalendar.calendar.dateInterval(of: .minute, for: now) else { return }
                do { try await Task.sleep(for: .seconds(minute.end.timeIntervalSince(now))) }
                catch { return }
            }
        }
        .task(id: refreshID) { await refresh() }
        .refreshable { await refresh() }
        .overlay { if isRefreshing && exams.isEmpty { ProgressView() } }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                CalendarExportButton(export: .exams)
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
        guard !isRefreshing, !SwiftDataStack.isPresentingDemo else { return }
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
