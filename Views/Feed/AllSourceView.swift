//
//  AllSourceView.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/8/25.
//

import SwiftData
import SwiftUI

struct AllSourceView: View {
    @AppStorage(FeedSelection.key, store: .standard) private var selection = FeedSelection()
    @AppStorage("readFeedURLList", store: .appGroup) private var readURLs: [String] = []
    @AppStorage("feedReadCutoffDate", store: .appGroup) private var cutoff: Date?
    @Query(sort: \FeedSource.name) private var sources: [FeedSource]

    @State private var search = ""
    @State private var showingSettings = false
    @State private var selectedURL: URL?
    @State private var refreshID = 0
    @State private var refreshing = false
    @State private var refreshError: String?
    @State private var failures = FeedFailures()

    private struct RefreshScope: Equatable {
        let account: UUID
        let store: ObjectIdentifier
    }

    private var refreshScope: RefreshScope {
        RefreshScope(account: ServerAccountStore.shared.sessionRevision,
                     store: ObjectIdentifier(SwiftDataStack.modelContext))
    }

    private var readState: FeedReadState { FeedReadState(urls: readURLs, cutoff: cutoff) }

    var body: some View {
        let reader = FeedReader(sources: sources, selection: selection, selectedURL: selectedURL, search: search)
        let state = readState
        let scope = refreshScope
        let affected = failures.affected(in: reader)
        let failureMessage = FeedFailures.message(for: affected)

        List {
            if let refreshError {
                ListLoadErrorRow(message: refreshError, isLoading: refreshing) { refreshID += 1 }
            } else if let failureMessage {
                let targets = Set(affected.map(\.url))
                VStack(alignment: .leading, spacing: 8) {
                    ListLoadErrorRow(message: failureMessage, isLoading: refreshing) {
                        await refresh(retrying: targets, expected: scope)
                    }
                    if targets.count > 1 {
                        Button("Review Sources") { showingSettings = true }
                    }
                }
                .buttonStyle(.borderless)
            }
            if !reader.sources.isEmpty {
                filters(reader, state: state)
                    .listRowSeparator(.hidden)
            }

            if reader.articles.isEmpty {
                if reader.sources.isEmpty && !sources.isEmpty {
                    ContentUnavailableView {
                        Label("All Sources Hidden", systemImage: "eye.slash")
                    } actions: {
                        Button("Choose Sources") { showingSettings = true }
                    }
                } else if refreshing {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView.search(text: search)
                } else if refreshError == nil, failureMessage == nil {
                    ContentUnavailableView {
                        Label("No Articles", systemImage: "newspaper")
                    } actions: {
                        Button("Refresh") { refreshID += 1 }
                    }
                }
            } else {
                ForEach(reader.articles) { article in
                    FeedView(feed: article, isRead: state.isRead(article)) {
                        // Read the latest state when navigation completes, not when the row was built.
                        if !readState.isRead(article) { readURLs = readState.markingRead([article]) }
                    }
                }
            }
        }
        .listStyle(.plain)
        .onChange(of: scope) {
            failures = FeedFailures()
            refreshError = nil
        }
        .onChange(of: reader.selected?.url) { _, url in selectedURL = url }
        .searchable(text: $search)
        .navigationTitle("Feed")
        .accountToolbar()
        .task(id: refreshID) { await refresh() }
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    refreshID += 1
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(refreshing)

                Button {
                    showingSettings = true
                } label: {
                    Label("Feed Source Settings", systemImage: "gearshape")
                }
                .accessibilityIdentifier("feed.settings")
            }
        }
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                FeedSettingsPage(failedURLs: failures.urls) { showingSettings = false }
            }
        }
    }

    private func filters(_ reader: FeedReader, state: FeedReadState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    sourceButton(selected: reader.selected == nil, url: nil) {
                        Text("All")
                    }
                    ForEach(reader.sources) { source in
                        let unread = source.feeds.contains { !state.isRead($0) }
                        sourceButton(selected: reader.selected == source, url: source.url) {
                            Label(source.name, systemImage: source.image ?? "newspaper")
                            if unread { Circle().frame(width: 6, height: 6) }
                        }
                        .accessibilityValue(unread ? Text("Unread") : Text(""))
                    }
                }
            }

            if reader.selected != nil, reader.articles.contains(where: { !state.isRead($0) }) {
                Button {
                    readURLs = readState.markingRead(reader.articles)
                } label: {
                    Label("Mark Displayed Articles as Read", systemImage: "checkmark.circle")
                }
                .font(.subheadline)
                .buttonStyle(.borderless)
            }
        }
    }

    private func sourceButton<Content: View>(
        selected: Bool, url: URL?, @ViewBuilder label: () -> Content
    ) -> some View {
        Button {
            selectedURL = url
        } label: {
            HStack(spacing: 6, content: label)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color(.systemBackground) : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(selected ? Color.primary : Color(.secondarySystemFill), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @MainActor
    private func refresh(retrying targets: Set<URL>? = nil, expected: RefreshScope? = nil) async {
        let scope = refreshScope
        guard !refreshing, expected == nil || expected == scope else { return }
        refreshing = true
        refreshError = nil
        defer { refreshing = false }
        var failed = Set<URL>()
        do {
            try await Feed.update(only: targets) { scope == refreshScope }
        } catch let error as FeedRefreshFailure {
            failed = Set(error.failures.map(\.url))
        } catch is CancellationError {
            return
        } catch {
            // A catalog failure on Retry must not turn that button into a full refresh.
            guard !Task.isCancelled, scope == refreshScope, targets == nil else { return }
            refreshError = error.localizedDescription
            return
        }
        guard !Task.isCancelled, scope == refreshScope else { return }
        failures.record(failed, retrying: targets)
    }
}
