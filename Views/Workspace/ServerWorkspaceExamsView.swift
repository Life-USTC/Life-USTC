import SwiftUI

struct ServerWorkspaceExamsView: View {
    @State private var model = ServerWorkspaceExamsModel()
    @Bindable private var account = ServerAccountStore.shared

    var body: some View {
        TimelineView(.everyMinute) { context in
            List {
                if !account.isAuthenticated {
                    ContentUnavailableView("Sign In Required", systemImage: "person.crop.circle",
                                           description: Text("Sign in to view exams for your subscriptions."))
                    NavigationLink("Sign In") { ServerAccountView() }
                } else {
                    Picker("Semester", selection: $model.semesterID) {
                        Text("All semesters").tag(Optional<Int>.none)
                        ForEach(model.semesters) { semester in
                            Text(semester.nameCn).tag(Optional(semester.id))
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
                    if model.exams.isEmpty && !model.isLoading && model.error == nil {
                        ContentUnavailableView("No Exams", systemImage: "graduationcap",
                                               description: Text("No exams are published for these subscriptions."))
                    }
                    let groups = model.groups(at: context.date)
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
        .task(id: account.sessionRevision) { await model.load() }
        .refreshable { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .serverSubscriptionsDidChange)) { _ in
            Task { await model.load() }
        }
        .overlay { if model.isLoading && model.exams.isEmpty { ProgressView() } }
    }

    @ViewBuilder
    private func examSection(_ title: LocalizedStringKey, exams: [ServerWorkspaceExam]) -> some View {
        if !exams.isEmpty {
            Section(title) {
                ForEach(exams) { exam in
                    NavigationLink {
                        ServerWorkspaceExamDetailView(examID: exam.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            exam.identity()
                            ServerWorkspaceExamTimeView(exam: exam)
                            let rooms = exam.examRooms.compactMap(\.room).filter { !$0.isEmpty }
                            if !rooms.isEmpty {
                                Label(rooms.joined(separator: ", "), systemImage: "mappin.and.ellipse")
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
    @State private var model = ServerWorkspaceExamsModel()
    @Bindable private var account = ServerAccountStore.shared

    var body: some View {
        List {
            if !account.isAuthenticated {
                ContentUnavailableView("Sign In Required", systemImage: "person.crop.circle",
                                       description: Text("Sign in to view exams for your subscriptions."))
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
                        ServerWorkspaceExamTimeView(exam: exam)
                        if let batch = exam.examBatch {
                            LabeledContent("Exam batch", value: ServerCatalogDisplay.name(batch.nameCn, batch.nameEn))
                        }
                        if let mode = exam.examMode, !mode.isEmpty { LabeledContent("Exam mode", value: mode) }
                    }
                    Section("Exam room") {
                        let rooms = exam.examRooms.compactMap(\.room).joined(separator: ", ")
                        if rooms.isEmpty { Text("Room unavailable").foregroundStyle(.secondary) }
                        else { Label(rooms, systemImage: "mappin.and.ellipse") }
                    }
                    Section {
                        NavigationLink("Teaching section") { ServerSectionDetailView(jwId: exam.section.jwId) }
                            .accessibilityIdentifier("workspace.exam.detail.section")
                    }
                } else if !model.isLoading && model.error == nil {
                    ContentUnavailableView("Exam unavailable", systemImage: "graduationcap",
                                           description: Text("This exam is no longer in your subscriptions."))
                }
            }
        }
        .navigationTitle("Exam Details")
        .accountToolbar()
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("workspace.exam.detail")
        .environment(\.timeZone, ProductCalendar.timeZone)
        .environment(\.calendar, ProductCalendar.calendar)
        .task(id: account.sessionRevision) { await model.load() }
        .refreshable { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .serverSubscriptionsDidChange)) { _ in
            Task { await model.load() }
        }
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

private struct ServerWorkspaceExamTimeView: View {
    let exam: ServerWorkspaceExam

    private var date: Text {
        if let date = exam.examDate {
            return Text(date, format: .dateTime.year().month().day())
        }
        return Text("Date unavailable")
    }

    var body: some View {
        Label {
            let time = Text(exam.clock.displayText).monospacedDigit()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    date
                    Text("·").foregroundStyle(.secondary).accessibilityHidden(true)
                    time
                }
                VStack(alignment: .leading, spacing: 4) {
                    date
                    time
                }
            }
        } icon: {
            Image(systemName: "calendar")
        }
        .font(.subheadline)
    }
}
