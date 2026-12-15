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
    @State private var refresh = LocalLearningRefresh()
    @State private var refreshFailed = false

    var body: some View {
        let homeworks = assignments.staged()
        List {
            if refreshFailed {
                ListLoadErrorRow(
                    message: "Couldn’t refresh Blackboard assignments.".localized,
                    isLoading: refresh.isRefreshing
                ) {
                    refreshID = UUID()
                }
            }
            Section {
                if homeworks.isEmpty && !refreshFailed && !refresh.isRefreshing {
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
