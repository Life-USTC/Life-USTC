import Combine
import Foundation
import Observation

extension ServerWorkspaceExam {
    fileprivate var semesterID: Int? { section.semesterId ?? section.semester?.id }

    func isPast(at date: Date) -> Bool {
        guard let examDate else { return false }
        return clock.completion(on: examDate) <= date
    }
}

@Observable
@MainActor
final class ServerWorkspaceExamsModel {
    var semesterID: Int?
    private(set) var isLoading = false
    private(set) var error: String?

    private let client: ServerClient
    private var snapshot: [ServerWorkspaceExam]?
    private var loadedRevision: UUID?
    private var generation = 0
    private var semesterOptions: [ServerSemester] = []
    @ObservationIgnored private var initialLoad: Task<Void, Never>?
    @ObservationIgnored private var subscriptionChanges: AnyCancellable?

    init(client: ServerClient = .shared, notifications: NotificationCenter = .default) {
        self.client = client
        // The list and its presented detail share one subscription and one snapshot.
        subscriptionChanges = notifications.publisher(for: .serverSubscriptionsDidChange)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in await self?.load() }
            }
    }

    var exams: [ServerWorkspaceExam] {
        guard ownsSnapshot, let snapshot else { return [] }
        guard let semesterID else { return snapshot }
        return snapshot.filter { $0.semesterID == semesterID }
    }

    struct Groups {
        var upcoming: [ServerWorkspaceExam] = []
        var undated: [ServerWorkspaceExam] = []
        var past: [ServerWorkspaceExam] = []

        var isEmpty: Bool { upcoming.isEmpty && undated.isEmpty && past.isEmpty }
    }

    func groups(at date: Date, showLast: [String] = []) -> Groups {
        var groups = Groups()
        let ordered = ExamOrder.showLast(showLast, in: exams) {
            ServerCatalogDisplay.name($0.section.course.nameCn, $0.section.course.nameEn)
        }
        for exam in ordered {
            if exam.examDate == nil {
                groups.undated.append(exam)
            } else if exam.isPast(at: date) {
                groups.past.append(exam)
            } else {
                groups.upcoming.append(exam)
            }
        }
        return groups
    }

    var semesters: [ServerSemester] { ownsSnapshot ? semesterOptions : [] }

    private func replaceSnapshot(with loaded: [ServerWorkspaceExam]) {
        snapshot = loaded
        // A refresh may still include a semester's ID while omitting its label.
        var remaining = Set(loaded.compactMap(\.semesterID))
        let supplied = loaded.compactMap { exam -> ServerSemester? in
            guard let semester = exam.section.semester, semester.id == exam.semesterID else { return nil }
            return semester
        }
        semesterOptions = (supplied + semesterOptions)
            .filter { remaining.remove($0.id) != nil }
            .sorted { ($0.startDate ?? .distantPast) > ($1.startDate ?? .distantPast) }
        if let semesterID, !semesterOptions.contains(where: { $0.id == semesterID }) {
            self.semesterID = nil
        }
    }

    func exam(id: Int) -> ServerWorkspaceExam? {
        ownsSnapshot ? snapshot?.first { $0.id == id } : nil
    }

    private var ownsSnapshot: Bool {
        client.isAuthenticated && loadedRevision == client.sessionRevision
    }

    /// Account changes can restart both view tasks. Even an empty response is a valid snapshot.
    func loadIfNeeded() async {
        resetForSessionIfNeeded()
        guard client.isAuthenticated, snapshot == nil else { return }
        if let initialLoad {
            await initialLoad.value
            return
        }
        guard !isLoading else { return }
        let revision = client.sessionRevision
        let task = Task { [weak self] in
            guard let self, revision == self.client.sessionRevision else { return }
            await self.load()
        }
        initialLoad = task
        await task.value
        if loadedRevision == revision { initialLoad = nil }
    }

    func load() async {
        generation += 1
        let requestGeneration = generation
        let revision = client.sessionRevision
        resetForSessionIfNeeded()
        error = nil
        isLoading = client.isAuthenticated
        guard client.isAuthenticated else { return }
        defer {
            if requestGeneration == generation {
                isLoading = false
                resetForSessionIfNeeded()
            }
        }
        do {
            let locale = Locale.current.language.languageCode?.identifier == "en" ? "en-us" : "zh-cn"
            let loaded = try await client.fetchAllSubscribedExams(
                filters: .init(locale: locale), expectedRevision: revision
            )
            guard requestGeneration == generation, revision == client.sessionRevision,
                  !Task.isCancelled else { return }
            replaceSnapshot(with: loaded)
        } catch is CancellationError {
            return
        } catch {
            guard requestGeneration == generation, revision == client.sessionRevision,
                  !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    private func resetForSessionIfNeeded() {
        guard loadedRevision != client.sessionRevision || !client.isAuthenticated else { return }
        initialLoad?.cancel()
        initialLoad = nil
        isLoading = false
        loadedRevision = client.sessionRevision
        snapshot = nil
        semesterOptions = []
        semesterID = nil
        error = nil
    }
}
