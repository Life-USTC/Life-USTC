import SwiftUI

enum ServerCatalogKind: String, CaseIterable, Identifiable {
    case sections, courses, teachers

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sections: String(localized: "Sections")
        case .courses: String(localized: "Courses")
        case .teachers: String(localized: "Teachers")
        }
    }
}

@Observable
@MainActor
final class ServerCatalogModel {
    var kind = ServerCatalogKind.sections {
        didSet { if oldValue != kind { resetResults() } }
    }
    var search = "" {
        didSet { if oldValue.trimmingCharacters(in: .whitespacesAndNewlines) != trimmedSearch { resetResults() } }
    }
    var semesterID: Int? {
        didSet { if kind == .sections, oldValue != semesterID { resetResults() } }
    }
    var educationLevelID: Int? {
        didSet { if kind == .courses, oldValue != educationLevelID { resetResults() } }
    }

    var semesters: [ServerSemester] = []
    var educationLevels: [NamedEntity] = []
    var sections: [ServerSectionSummary] = []
    var courses: [ServerCourseSummary] = []
    var teachers: [ServerTeacherSummary] = []
    var isLoading = false
    private(set) var requestID = 0
    var semesterError: String?
    var metadataError: String?
    var total = 0
    var hasMore = false

    private let client: ServerClient
    private var failure: (message: String, append: Bool)?
    private var page = 0
    private var generation = 0

    init(client: ServerClient = .shared) {
        self.client = client
    }

    var trimmedSearch: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    var hasLoadedPage: Bool { page > 0 }
    var error: String? { failure?.message }
    var failedAppend: Bool { failure?.append == true }

    // Invalidate before debounce. Even an edit immediately undone needs a new task.
    private func resetResults() {
        requestID += 1
        generation += 1
        sections = []
        courses = []
        teachers = []
        total = 0
        page = 0
        hasMore = false
        isLoading = false
        failure = nil
    }

    var isEmpty: Bool {
        switch kind {
        case .sections: sections.isEmpty
        case .courses: courses.isEmpty
        case .teachers: teachers.isEmpty
        }
    }

    func loadSemesters() async {
        semesterError = nil
        do {
            let semesters = try await client.fetchAllSemesters()
            guard !Task.isCancelled else { return }
            self.semesters = semesters
        } catch {
            guard !Task.isCancelled else { return }
            semesterError = error.localizedDescription
        }
    }

    func loadMetadata() async {
        metadataError = nil
        do {
            let metadata = try await client.fetchCatalogMetadata()
            guard !Task.isCancelled else { return }
            educationLevels = metadata.educationLevels
        } catch {
            guard !Task.isCancelled else { return }
            metadataError = error.localizedDescription
        }
    }

    func loadIfNeeded() async {
        // A suspended initial read can still be winding down after navigation.
        guard !hasLoadedPage, error == nil else { return }
        await load()
    }

    func retry() async {
        guard let failure, !isLoading else { return }
        await load(append: failure.append)
    }

    func load(append: Bool = false) async {
        guard !Task.isCancelled else { return }
        if append && (isLoading || !hasMore) { return }
        generation += 1
        let requestGeneration = generation
        let nextPage = append ? page + 1 : 1
        let search = trimmedSearch
        let query = search.isEmpty ? nil : search
        isLoading = true
        defer {
            if requestGeneration == generation { isLoading = false }
        }
        func accept<Row>(_ result: PaginatedResponse<Row>, into rows: inout [Row]) throws {
            guard requestGeneration == generation, !Task.isCancelled else { return }
            let pagination = result.pagination
            guard pagination.page == nextPage else {
                throw ServerError.serverError("The server returned an unexpected catalog page.".localized)
            }
            if append {
                rows.append(contentsOf: result.data)
            } else {
                rows = result.data
            }
            page = pagination.page
            total = pagination.total
            hasMore = page < pagination.totalPages
            failure = nil
        }
        do {
            switch kind {
            case .sections:
                let result = try await client.searchSections(
                    query: query, semesterId: semesterID,
                    page: nextPage, pageSize: 30
                )
                try accept(result, into: &sections)
            case .courses:
                let result = try await client.searchCourses(
                    query: query, educationLevelId: educationLevelID,
                    page: nextPage, pageSize: 30
                )
                try accept(result, into: &courses)
            case .teachers:
                let result = try await client.searchTeachers(
                    query: query, page: nextPage, pageSize: 30
                )
                try accept(result, into: &teachers)
            }
        } catch {
            guard requestGeneration == generation, !Task.isCancelled else { return }
            failure = (error.localizedDescription, append)
        }
    }
}

struct ServerCatalogView: View {
    @State private var model = ServerCatalogModel()

    var body: some View {
        List {
            Section {
                Picker("Catalog", selection: $model.kind) {
                    ForEach(ServerCatalogKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("catalog_kind")

                if model.kind == .sections {
                    Picker("Semester", selection: $model.semesterID) {
                        Text("All semesters").tag(nil as Int?)
                        ForEach(model.semesters) { semester in
                            Text(ServerCatalogDisplay.semesterName(semester)).tag(Optional(semester.id))
                        }
                    }
                    .accessibilityIdentifier("catalog_semester")
                }
                if model.kind == .courses {
                    Picker("Education level", selection: $model.educationLevelID) {
                        Text("All").tag(nil as Int?)
                        ForEach(model.educationLevels) { level in
                            Text(ServerCatalogDisplay.educationLevelName(level)).tag(Optional(level.id))
                        }
                    }
                    .accessibilityIdentifier("catalog_education_level")
                }
                NavigationLink {
                    ServerPublicScheduleView()
                } label: {
                    Label("Public schedule", systemImage: "calendar")
                }
                .accessibilityIdentifier("catalog_public_schedule")
            }

            if let error = model.metadataError, model.kind == .courses {
                Section {
                    Text(error).foregroundStyle(.secondary)
                    Button("Retry education levels") { Task { await model.loadMetadata() } }
                }
            }

            if let error = model.semesterError, model.kind == .sections {
                Section {
                    Text(error).foregroundStyle(.secondary)
                    Button("Retry semesters") { Task { await model.loadSemesters() } }
                }
            }

            if !model.failedAppend { loadError }

            if model.hasLoadedPage && model.isEmpty && !model.isLoading && model.error == nil {
                ContentUnavailableView.search(text: model.search)
            }

            Section {
                switch model.kind {
                case .sections:
                    ForEach(model.sections) { section in
                        NavigationLink {
                            ServerSectionDetailView(jwId: section.jwId)
                        } label: {
                            ServerSectionRow(section: section)
                        }
                        .accessibilityIdentifier("catalog_section_\(section.jwId)")
                    }
                case .courses:
                    ForEach(model.courses) { course in
                        NavigationLink {
                            ServerCourseDetailView(jwId: course.jwId)
                        } label: {
                            ServerCourseIdentityView(
                                code: course.code,
                                name: ServerCatalogDisplay.name(course.nameCn, course.nameEn)
                            )
                        }
                        .accessibilityIdentifier("catalog_course_\(course.jwId)")
                    }
                case .teachers:
                    ForEach(model.teachers) { teacher in
                        NavigationLink {
                            ServerTeacherDetailView(id: teacher.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ServerCatalogDisplay.name(teacher.nameCn, teacher.nameEn))
                                if let department = teacher.department {
                                    Text(ServerCatalogDisplay.name(department.nameCn, department.nameEn))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("catalog_teacher_\(teacher.id)")
                    }
                }
            } footer: {
                if !model.isEmpty { Text("\(model.total) results").foregroundStyle(Color.primary) }
            }

            if model.isLoading || (!model.hasLoadedPage && model.error == nil) {
                ProgressView().frame(maxWidth: .infinity)
            } else if model.failedAppend {
                loadError
            } else if model.hasMore && model.error == nil {
                Button("Load more") { Task { await model.load(append: true) } }
                    .accessibilityIdentifier("catalog_load_more")
            }
        }
        .navigationTitle("Catalog")
        .accountToolbar()
        .searchable(
            text: $model.search,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search"
        )
        .task { await model.loadSemesters() }
        .task { await model.loadMetadata() }
        .task(id: model.requestID) {
            if !model.trimmedSearch.isEmpty {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
            await model.loadIfNeeded()
        }
        .refreshable { await model.load() }
    }

    @ViewBuilder
    private var loadError: some View {
        if let error = model.error, !model.isLoading {
            Section {
                Text(error).foregroundStyle(.secondary)
                Button("Retry") { Task { await model.retry() } }
                    .accessibilityIdentifier("catalog_retry")
            }
        }
    }
}

enum ServerCatalogDisplay {
    static func semesterName(_ semester: ServerSemester, locale: Locale = .current) -> String {
        let name = semester.nameCn.trimmingCharacters(in: .whitespacesAndNewlines)
        guard locale.language.languageCode?.identifier == "en",
              name.range(of: #"^\d{4}年(春|秋)季学期$"#, options: .regularExpression) != nil else {
            return semester.nameCn
        }
        return "\(name.contains("春") ? "Spring" : "Fall") \(name.prefix(4))"
    }

    static func educationLevelName(_ level: NamedEntity, locale: Locale = .current) -> String {
        guard locale.language.languageCode?.identifier == "en",
              let english = level.nameEn, let first = english.first else { return level.nameCn }
        return String(first).uppercased(with: locale) + english.dropFirst()
    }

    static func campusName(_ campus: NamedEntity, locale: Locale = .current) -> String {
        let chinese = campus.nameCn.trimmingCharacters(in: .whitespacesAndNewlines)
        guard locale.language.languageCode?.identifier == "en" else { return chinese }
        // A Chinese response carries the localized English name in its secondary field.
        for case let label? in [campus.namePrimary, campus.nameSecondary, campus.nameEn] {
            let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty, text != chinese { return text }
        }
        return chinese
    }

    static func name(_ chinese: String, _ english: String?) -> String {
        if Locale.current.language.languageCode?.identifier == "en", let english, !english.isEmpty {
            return english
        }
        return chinese
    }
}

struct ServerSectionRow: View {
    let section: ServerSectionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ServerSectionIdentityView(
                courseName: section.course.map { ServerCatalogDisplay.name($0.nameCn, $0.nameEn) },
                teachers: (section.teachers ?? []).map { ServerCatalogDisplay.name($0.nameCn, $0.nameEn) },
                code: section.code,
                semester: section.semester.map { ServerCatalogDisplay.semesterName($0) }
            )
            if section.retiredAt != nil {
                Label("Historical section", systemImage: "clock.arrow.circlepath")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
