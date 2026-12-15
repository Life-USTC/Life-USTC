//
//  HomeworkDetailView.swift
//  Life@USTC
//
//  Created by TianKai Ma on 2023/12/1.
//

import SwiftData
import SwiftUI

private struct HomeworkView: View {
    let homework: Homework

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading) {
                Text(homework.title)
                    .font(.system(.title2, weight: .bold))
                    .foregroundColor(homework.isFinished ? .gray : .primary)

                Text(homework.courseName)
                    .font(.subheadline)
                    .foregroundColor(.gray)

                Spacer(minLength: 25)

                HStack {
                    Image(systemName: "calendar.badge.clock")
                    Text(homework.dueDate, style: .date)
                    Text(homework.dueDate, style: .time)
                }
                .font(.callout)
            }

            Spacer()

            if homework.isFinished {
                Text("Finished")
                    .fontWeight(.bold)
                    .foregroundColor(.gray)

            } else {
                Text(homework.dueDate, style: .relative)
                    .fontWeight(.bold)
                    .foregroundColor(
                        homework.daysLeft <= 1 ? .red : homework.color
                    )
            }
        }
        .padding(.vertical, 2)
    }
}

struct HomeworkDetailView: View {
    @Query(sort: \Homework.dueDate) private var assignments: [Homework]
    @State private var refreshID = UUID()
    @State private var isRefreshing = false
    @State private var refreshFailed = false

    var body: some View {
        let homeworks = assignments.staged()
        List {
            if refreshFailed {
                ListLoadErrorRow(
                    message: "Couldn’t refresh Blackboard assignments.".localized,
                    isLoading: isRefreshing
                ) {
                    refreshID = UUID()
                }
            }
            Section {
                if homeworks.isEmpty && !refreshFailed && !isRefreshing {
                    ContentUnavailableView(
                        "No Homework",
                        systemImage: "checkmark.seal.fill"
                    )
                } else {
                    ForEach(homeworks) { homework in
                        HomeworkView(homework: homework)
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
        .accountToolbar()
        .task(id: refreshID) { await refresh() }
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    refreshID = UUID()
                } label: {
                    if isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .accessibilityLabel("Refresh")
                .disabled(isRefreshing)
            }
        }
    }

    private func refresh() async {
        guard !isRefreshing, !Task.isCancelled else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            try await Homework.update()
            refreshFailed = false
        } catch is CancellationError {
            return
        } catch let error as URLError where error.code == .cancelled {
            return
        } catch {
            if !Task.isCancelled { refreshFailed = true }
        }
    }
}
