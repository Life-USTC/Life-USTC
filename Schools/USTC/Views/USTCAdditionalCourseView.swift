import SwiftUI

struct USTCAdditionalCourseView: View {
    @Environment(\.locale) private var locale
    @AppStorage("ustcStudentType", store: .appGroup) private var studentType: USTCStudentType = .graduate

    var body: some View {
        AdditionalCourseList {
            try await USTCCurriculumCatalog.shared.terms().sorted { $0.startDate > $1.startDate }
        } content: { terms in
            Section {
                ForEach(terms) { term in
                    NavigationLink {
                        AdditionalCourseSectionView(term: term)
                    } label: {
                        termLabel(term)
                    }
                    .accessibilityIdentifier("additional_term_\(term.id)")
                }
            } header: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Choose courses you audit or help teach. Refresh your local timetable to see them. Your enrollment and subscriptions stay the same.")
                    if studentType == .graduate {
                        Text("Graduate timetables only include the current semester.")
                    }
                }
                .textCase(nil)
            }
        }
        .navigationTitle("Select Additional Course")
    }

    private func termLabel(_ term: USTCCurriculumCatalog.Term) -> some View {
        let current = term.contains(.now)
        let style = Date.FormatStyle(
            date: .abbreviated, time: .omitted, locale: locale,
            calendar: ProductCalendar.calendar, timeZone: ProductCalendar.timeZone
        )
        return VStack(alignment: .leading, spacing: 4) {
            if current {
                Text("Current semester")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
            }
            Text(term.name)
                .fontWeight(current ? .semibold : .regular)
            Text(verbatim: "\(term.startDate.formatted(style)) – \(term.endDate.formatted(style))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

private struct AdditionalCourseSectionView: View {
    let term: USTCCurriculumCatalog.Term
    @AppStorage(AdditionalCourseSelection.key) private var selected: [String: [Int]] = [:]
    @State private var search = ""

    var body: some View {
        AdditionalCourseList {
            try await USTCCurriculumCatalog.shared.sectionIndex(semesterID: term.id).sections
        } content: { sections in
            let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
            let matches = query.isEmpty ? sections : sections.filter { $0.matches(query) }
            let chosen = Set(selected[String(term.id)] ?? [])
            if sections.isEmpty {
                ContentUnavailableView("No courses this semester", systemImage: "book.closed")
            } else if matches.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ForEach(matches, id: \.jwId) { section in
                    courseRow(section, selected: chosen.contains(section.jwId))
                }
            }
        }
        .navigationTitle(term.name)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Course, teacher, or code")
    }

    private func courseRow(_ section: USTCCurriculumCatalog.SectionIndex.Section, selected: Bool) -> some View {
        Button {
            AdditionalCourseSelection.toggle(section.jwId, in: term.id, selections: &self.selected)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(section.name)
                        .foregroundStyle(.primary)
                    if !section.teacherNames.isEmpty {
                        Text(section.teacherNames)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(section.code)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("additional_section_\(section.jwId)")
    }
}

private struct AdditionalCourseList<Item, Content: View>: View {
    let load: () async throws -> [Item]
    @ViewBuilder let content: ([Item]) -> Content

    @State private var items: [Item]?
    @State private var failed = false
    @State private var attempt = 0
    @State private var progress = LocalLearningRefresh()

    var body: some View {
        List {
            if failed {
                Section {
                    Button("Retry") { attempt += 1 }
                        .accessibilityIdentifier("additional_courses_retry")
                } header: {
                    Text("Couldn’t load the course catalog.")
                        .textCase(nil)
                }
            }
            if let items {
                content(items)
            } else if !failed {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        }
        .task(id: attempt) { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        let result = await progress.run {
            failed = false
            let updated = try await load()
            try Task.checkCancellation()
            items = updated
        }
        if case .failed = result { failed = true }
    }
}
