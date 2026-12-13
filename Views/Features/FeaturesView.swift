//
//  FeaturesView.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2022/12/17.
//

import SwiftUI

struct FeatureSection: Identifiable {
    let id: String
    let features: [FeatureWithView]

    private static let order = ["Public", "AAS", "Meeting Rooms", "Web", "Feed"]

    static func matching(
        _ search: String,
        in sections: [String: [FeatureWithView]],
        localize: (String) -> String = { $0.localized }
    ) -> [FeatureSection] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return sections.compactMap { key, features -> FeatureSection? in
            let matches = features.filter { feature in
                query.isEmpty || [feature.title, feature.subTitle].contains { field in
                    !field.isEmpty && (field.localizedStandardContains(query)
                        || localize(field).localizedStandardContains(query))
                }
            }
            return matches.isEmpty ? nil : FeatureSection(id: key, features: matches)
        }.sorted { first, second in
            let lhs = order.firstIndex(of: first.id) ?? order.count
            let rhs = order.firstIndex(of: second.id) ?? order.count
            return lhs == rhs ? first.id < second.id : lhs < rhs
        }
    }
}

struct FeaturesView: View {
    private enum Style: String {
        case list, grid

        var next: Style { self == .grid ? .list : .grid }
        var icon: String { self == .grid ? "square.grid.2x2" : "list.bullet.below.rectangle" }
        var action: LocalizedStringKey { self == .grid ? "Show as Grid" : "Show as List" }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("featureViewStyle") private var style: Style = .grid
    @State private var searchText = ""

    var body: some View {
        let sections = FeatureSection.matching(searchText, in: collectFeatures())
        Group {
            switch style {
            case .grid:
                grid(sections)
            case .list:
                List {
                    ForEach(sections) { section in
                        Section(LocalizedStringKey(section.id)) {
                            ForEach(section.features) { feature in
                                link(feature)
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if sections.isEmpty {
                ContentUnavailableView.search(text: searchText)
                    .accessibilityIdentifier("feature_search_empty")
            }
        }
        .navigationTitle("Features")
        .accountToolbar()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    withAnimation { style = style.next }
                } label: {
                    Label(style.next.action, systemImage: style.next.icon)
                }
                .accessibilityIdentifier("feature_layout")
            }
        }
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
    }

    private func grid(_ sections: [FeatureSection]) -> some View {
        ScrollView {
            LazyVStack(spacing: 20) {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(LocalizedStringKey(section.id))
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        LazyVGrid(columns: FeatureLabelStyle.columns(for: typeSize), spacing: 12) {
                            ForEach(section.features) { feature in
                                link(feature)
                            }
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground))
    }

    private func link(_ feature: FeatureWithView) -> some View {
        NavigationLink {
            AnyView(feature.destinationView())
        } label: {
            let label = Label(LocalizedStringKey(feature.title), systemImage: feature.image)
            if style == .grid {
                label.labelStyle(FeatureLabelStyle())
            } else {
                label.symbolRenderingMode(.hierarchical)
            }
        }
        .accessibilityIdentifier(feature.identifier ?? "")
    }

    private func collectFeatures() -> [String: [FeatureWithView]] {
        var results: [String: [FeatureWithView]] = [:]

        results["Public"] = [
            .init(
                image: "figure.run",
                title: "Second Classroom",
                subTitle: "Activities, organizers, calendars, and reminders",
                destinationView: { YoungCommunityView() },
                identifier: "feature_young_community"
            )
        ]

        results["AAS"] = [
            .init(
                image: "book",
                title: "Curriculum",
                subTitle: "",
                destinationView: { CurriculumDetailView() },
                identifier: "feature_curriculum"
            ),
            .init(
                image: "calendar.badge.clock",
                title: "Exam",
                subTitle: "",
                destinationView: { ExamDetailView() },
                identifier: "feature_exam"
            ),
            .init(
                image: "graduationcap",
                title: "Score",
                subTitle: "",
                destinationView: { ScoreDetailView() },
                identifier: "feature_score"
            ),
        ]

        return results.merging(SchoolSystem.current.features, uniquingKeysWith: +)
    }
}
