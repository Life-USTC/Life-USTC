import SwiftUI

struct ServerWorkspaceExamsView: View {
    @State private var model = ServerWorkspaceExamsModel()
    @Bindable private var account = ServerAccountStore.shared
    @AppStorage(ExamOrder.preferenceKey, store: .appGroup) private var showLast: [String] = []

    var body: some View {
        TimelineView(.everyMinute) { context in
            List {
                if !account.isAuthenticated {
                    ContentUnavailableView("Sign In Required", systemImage: "person.crop.circle",
                                           description: Text("Sign in to view exams for your favorite classes."))
                    NavigationLink("Sign In") { ServerAccountView() }
                } else {
                    Picker("Semester", selection: $model.semesterID) {
                        Text("All semesters").tag(Optional<Int>.none)
                        ForEach(model.semesters) { semester in
                            Text(ServerCatalogDisplay.semesterName(semester)).tag(Optional(semester.id))
                        }
                    }
                    .accessibilityIdentifier("workspace.exams.semester")

                    if let error = model.error {
                        Section {
                            Text(error).foregroundStyle(.red)
                            Button("Retry") { Task { await model.load() } }
                                .accessibilityIdentifier("workspace.exams.retry")
                        }
                    }
                    let groups = model.groups(at: context.date, showLast: showLast)
                    if groups.isEmpty && !model.isLoading && model.error == nil {
                        ContentUnavailableView("No Exams", systemImage: "graduationcap",
                                               description: Text("No exams are published for these classes."))
                    }
                    examSection("Upcoming exams", exams: groups.upcoming)
                    examSection("Date unavailable", exams: groups.undated)
                    examSection("Past exams", exams: groups.past)
                }
            }
        }
        .navigationTitle("Exams")
        .accountToolbar()
        .accessibilityIdentifier("workspace.exams.list")
        .environment(\.timeZone, ProductCalendar.timeZone)
        .environment(\.calendar, ProductCalendar.calendar)
        .task(id: account.sessionRevision) { await model.loadIfNeeded() }
        .refreshable { await model.load() }
        .overlay { if model.isLoading && model.exams.isEmpty { ProgressView() } }
    }

    @ViewBuilder
    private func examSection(_ title: LocalizedStringKey, exams: [ServerWorkspaceExam]) -> some View {
        if !exams.isEmpty {
            Section(title) {
                ForEach(exams) { exam in
                    NavigationLink {
                        ServerWorkspaceExamDetailView(examID: exam.id, model: model)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            exam.identity()
                            ExamTimeLabel(date: exam.examDate, clock: exam.clock)
                            let rooms = exam.examRooms.roomSummary
                            if !rooms.isEmpty {
                                Label(rooms, systemImage: "mappin.and.ellipse")
                                    .font(.subheadline)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("workspace.exam.\(exam.id)")
                }
            }
        }
    }
}

struct ServerWorkspaceExamDetailView: View {
    let examID: Int
    @State private var model: ServerWorkspaceExamsModel
    @Bindable private var account = ServerAccountStore.shared

    init(examID: Int, model: ServerWorkspaceExamsModel? = nil) {
        self.examID = examID
        _model = State(initialValue: model ?? ServerWorkspaceExamsModel())
    }

    var body: some View {
        List {
            if !account.isAuthenticated {
                ContentUnavailableView("Sign In Required", systemImage: "person.crop.circle",
                                       description: Text("Sign in to view exams for your favorite classes."))
                NavigationLink("Sign In") { ServerAccountView() }
            } else {
                if let error = model.error {
                    Section {
                        Text(error).foregroundStyle(.red)
                        Button("Retry") { Task { await model.load() } }
                            .accessibilityIdentifier("workspace.exam.detail.retry")
                    }
                }
                if let exam = model.exam(id: examID) {
                    Section {
                        exam.identity(prominence: .detail)
                        ExamTimeLabel(date: exam.examDate, clock: exam.clock)
                        if let batch = exam.examBatch {
                            LabeledContent("Exam batch", value: ServerCatalogDisplay.name(batch.nameCn, batch.nameEn))
                        }
                        if let mode = exam.examMode, !mode.isEmpty { LabeledContent("Exam mode", value: mode) }
                    }
                    Section("Exam room") {
                        let rooms = exam.examRooms.roomSummary
                        if rooms.isEmpty { Text("Room unavailable").foregroundStyle(.secondary) }
                        else { Label(rooms, systemImage: "mappin.and.ellipse") }
                    }
                    Section {
                        NavigationLink("Teaching section") { ServerSectionDetailView(jwId: exam.section.jwId) }
                            .accessibilityIdentifier("workspace.exam.detail.section")
                    }
                } else if !model.isLoading && model.error == nil {
                    ContentUnavailableView("Exam unavailable", systemImage: "graduationcap",
                                           description: Text("This exam is no longer in your favorite classes."))
                }
            }
        }
        .navigationTitle("Exam Details")
        .accountToolbar()
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("workspace.exam.detail")
        .environment(\.timeZone, ProductCalendar.timeZone)
        .environment(\.calendar, ProductCalendar.calendar)
        .task(id: account.sessionRevision) { await model.loadIfNeeded() }
        .refreshable { await model.load() }
        .overlay { if model.isLoading && model.exam(id: examID) == nil { ProgressView() } }
    }
}

private extension ServerWorkspaceExam {
    @MainActor
    func identity(prominence: ServerCatalogIdentityProminence = .row) -> some View {
        ServerSectionIdentityView(
            courseName: ServerCatalogDisplay.name(section.course.nameCn, section.course.nameEn),
            teachers: [], code: section.code,
            semester: section.semester.map { ServerCatalogDisplay.semesterName($0) },
            prominence: prominence
        )
    }
}
