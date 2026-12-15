//
//  HomeworkDetailView.swift
//  Life@USTC
//
//  Created by TianKai Ma on 2023/12/1.
//

import SwiftData
import SwiftUI

struct BlackboardAssignmentRow: View {
    @Environment(\.locale) private var locale
    let homework: Homework
    let date: Date

    var body: some View {
        let passed = homework.deadlinePassed(at: date)
        let status = passed ? Text("Deadline passed") : Text(homework.dueDate, style: .relative)
        let deadline = homework.deadlineLabel(locale: locale)
        let calendar = Label(deadline, systemImage: "calendar.badge.clock")
        VStack(alignment: .leading, spacing: 6) {
            Text(homework.title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(homework.courseName)
                .font(.subheadline)
                .foregroundStyle(Color.primary.opacity(0.8))

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    calendar
                    Spacer(minLength: 0)
                    countdown(status, passed: passed)
                }
                VStack(alignment: .leading, spacing: 4) {
                    calendar
                    countdown(status, passed: passed)
                }
            }
            .font(.callout)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [homework.title, homework.courseName, deadline].joined(separator: ", ")))
        .accessibilityValue(status)
        .accessibilityIdentifier("blackboard.assignment")
    }

    private func countdown(_ status: Text, passed: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if !passed && homework.daysLeft(at: date) <= 1 {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
            }
            status
                .fontWeight(passed ? .regular : .semibold)
                .foregroundStyle(.primary)
        }
    }
}

struct HomeworkDetailView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    @AppStorage("appShouldPresentDemo", store: .appGroup) private var isDemo = false
    @State private var date = Date.now
    @Query(sort: \Homework.dueDate) private var cached: [Homework]
    @State private var refreshID = UUID()
    @State private var refresh = LocalLearningRefresh()
    @State private var refreshFailed = false
    private let homework = BlackboardHomeworkRefresh.shared

    private var assignments: [Homework] {
        guard SwiftDataStack.container(forDemo: isDemo) === context.container else { return [] }
        if isDemo { return cached }
        return homework.visibleAssignments(in: context.container, cached: cached)
    }

    var body: some View {
        let schedule = HomeworkSchedule(sortedByDeadline: assignments, at: date)
        let awaitingRefresh = !isDemo && homework.awaitingRefresh
        List {
            if !isDemo && (refreshFailed || (awaitingRefresh && !refresh.isRefreshing)) {
                ListLoadErrorRow(
                    message: refreshFailed
                        ? "Couldn’t refresh Blackboard assignments.".localized
                        : "Refresh to load Blackboard assignments for this sign-in.".localized,
                    isLoading: refresh.isRefreshing
                ) {
                    refreshID = UUID()
                }
            }
            Section {
                if schedule.rows.isEmpty && !awaitingRefresh && !refreshFailed && !refresh.isRefreshing {
                    ContentUnavailableView(
                        "No Homework",
                        systemImage: "checkmark.seal.fill"
                    )
                } else {
                    ForEach(schedule.rows) { homework in
                        BlackboardAssignmentRow(homework: homework, date: date)
                    }
                }
            } header: {
                EmptyView()
            } footer: {
                Text("disclaimer")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("Homework (BB)")
        .task(id: scenePhase == .active ? schedule.nextUpdate : nil) { [next = schedule.nextUpdate] in
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                let now = Date.now
                date = now
                guard let next, next > now else { return }
                do { try await Task.sleep(for: .seconds(next.timeIntervalSince(now))) }
                catch { return }
            }
        }
        .accountToolbar()
        .task(id: refreshID) { await load() }
        .refreshable { await load() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    refreshID = UUID()
                } label: {
                    if refresh.isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .accessibilityLabel("Refresh")
                .disabled(refresh.isRefreshing)
            }
        }
    }

    private func load() async {
        switch await refresh.run(Homework.update) {
        case .refreshed: refreshFailed = false
        case .failed: refreshFailed = true
        case .skipped: break
        }
    }
}
