//
//  ScoreView.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2023/1/12.
//

import SwiftData
import SwiftUI

private enum SortPreference: String, CaseIterable {
    case gpa = "GPA"
    case code = "Course Code"
}

struct ScoreDetailView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<ScoreSheet> { $0.uniqueID == 0 }) private var scoreSheets: [ScoreSheet]
    @AppStorage("appShouldPresentDemo", store: .appGroup) private var isDemo = false
    @State private var refresh = LocalLearningRefresh()
    @State private var refreshID = UUID()
    @State private var refreshFailed = false
    private let grades = USTCScoreRefresh.shared

    private var scoreSheet: ScoreSheet? {
        guard SwiftDataStack.container(forDemo: isDemo) === context.container else { return nil }
        if isDemo { return scoreSheets.first }
        return grades.visibleSheet(in: context.container, cached: scoreSheets.first)
    }

    @State private var hiddenTerms = Set<ScoreSheet.Term.ID>()
    @State private var sortPreference: SortPreference? = .gpa

    @State private var showShareSheet = false
    @State private var exportedImage: UIImage?

    private func semesterButton(_ terms: [ScoreSheet.Term]) -> some View {
        Menu {
            ForEach(terms) { term in
                Button {
                    hiddenTerms.formSymmetricDifference([term.id])
                } label: {
                    HStack {
                        if !hiddenTerms.contains(term.id) {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                        Text(term.name)
                    }
                }
                .menuActionDismissBehavior(.disabled)
            }
        } label: {
            Label(
                "Choose Semester",
                systemImage: "square.dashed.inset.filled"
            )
        }
    }

    private var sortButton: some View {
        Menu {
            ForEach(SortPreference.allCases, id: \.self) { preference in
                Button {
                    sortPreference = sortPreference == preference ? nil : preference
                } label: {
                    HStack {
                        if sortPreference == preference {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                        Text(preference.rawValue.localized)
                    }
                }
                .menuActionDismissBehavior(.disabled)
            }
        } label: {
            if let sortPreference {
                Label("Sort by: \(sortPreference.rawValue.localized)", systemImage: "number.square")
            } else {
                Label("Sort by: Default", systemImage: "number.square")
            }
        }
    }

    private func rankingView(_ sheet: ScoreSheet, terms: [ScoreSheet.Term]) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(sheet.majorName)
                        Spacer()
                        rank(sheet)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(sheet.majorName)
                        rank(sheet)
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.primary.opacity(0.8))
                Text("GPA: \(String(format: "%.2f", sheet.gpa))")
                    .font(.title2)
                    .bold()
            }
        } header: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    semesterButton(terms)
                    sortButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    semesterButton(terms)
                    sortButton
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    @ViewBuilder
    private func rank(_ sheet: ScoreSheet) -> some View {
        if sheet.majorRank > 0, sheet.majorStdCount > 0 {
            Text("\("Ranking:".localized) \(sheet.majorRank) / \(sheet.majorStdCount)")
        }
    }

    private var listContent: some View {
        Group {
            if let sheet = scoreSheet, !sheet.entries.isEmpty {
                let terms = sheet.terms(sortByGPA: sortPreference == .gpa)
                rankingView(sheet, terms: terms)
                ForEach(terms.filter { !hiddenTerms.contains($0.id) }) { term in
                    Section {
                        ForEach(term.entries, id: \.lessonCode) { entry in
                            ScoreEntryView(entry: entry, average: sheet.gpa)
                        }
                    } header: {
                        Text(term.name)
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.primary.opacity(0.8))
                    }
                }
            } else if isDemo || (!refreshFailed && !refresh.isRefreshing && !grades.awaitingRefresh) {
                ContentUnavailableView(
                    "No Score Data",
                    systemImage: "chart.bar.doc.horizontal",
                    description: Text("Your scores will appear here once available")
                )
            }
        }
    }

    @MainActor
    func generateLongScreenshot() -> UIImage? {
        let renderer = ImageRenderer(content: listContent
            .padding(20)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        )
        renderer.scale = 3.0
        renderer.isOpaque = true
        return renderer.uiImage
    }

    var body: some View {
        List {
            if !isDemo && (refreshFailed || (grades.awaitingRefresh && !refresh.isRefreshing)) {
                ListLoadErrorRow(
                    message: refreshFailed
                        ? "Couldn’t load a complete grade report.".localized
                        : "Refresh to load grades for this sign-in.".localized,
                    isLoading: refresh.isRefreshing
                ) {
                    refreshID = UUID()
                }
            }
            listContent
        }
        .refreshable { await load() }
        .task(id: refreshID) { await load() }
        .navigationTitle("Score")
        .accountToolbar()
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    if let sheet = scoreSheet, !sheet.entries.isEmpty, let image = generateLongScreenshot() {
                        exportedImage = image
                        showShareSheet = true
                    }
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .disabled(scoreSheet?.entries.isEmpty != false)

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
        .sheet(isPresented: $showShareSheet, onDismiss: { exportedImage = nil }) {
            if let image = exportedImage, scoreSheet != nil {
                ShareSheet(items: [image])
            }
        }
        .onChange(of: grades.session) {
            showShareSheet = false
            exportedImage = nil
            hiddenTerms.removeAll()
            refreshFailed = false
        }
    }

    private func load() async {
        switch await refresh.run(ScoreSheet.update) {
        case .refreshed: refreshFailed = false
        case .failed: refreshFailed = true
        case .skipped: break
        }
    }
}
