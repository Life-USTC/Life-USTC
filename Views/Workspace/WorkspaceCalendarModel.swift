import SwiftUI

@Observable
@MainActor
final class ServerWorkspaceCalendarModel {
    var mode: WorkspaceCalendarMode = .week
    var selectedSemesterID: Int?
    private var semesterSnapshot: [ServerSemester] = []
    private var semesterRevision: UUID?
    private var semesterGeneration = 0
    private(set) var semesterError: String?
    var referenceDate = Date()
    var rangeOverride: ServerCalendarRange?
    private var snapshot: [ServerPersonalCalendarEvent] = []
    private(set) var isLoading = false
    private(set) var error: String?

    private let client: ServerClient
    private var generation = 0
    private var loadedRequest: Request?

    init(client: ServerClient = .shared) { self.client = client }

    /// A semester can keep its ID after the university corrects its dates.
    struct Request: Equatable {
        let revision: UUID
        let range: ServerCalendarRange?
    }

    func request(for revision: UUID) -> Request { Request(revision: revision, range: range) }

    private var snapshotKey: Request { request(for: client.sessionRevision) }

    var hasSnapshot: Bool {
        client.isAuthenticated && loadedRequest == snapshotKey
    }

    var events: [ServerPersonalCalendarEvent] { hasSnapshot ? snapshot : [] }

    var semesters: [ServerSemester] {
        client.isAuthenticated && semesterRevision == client.sessionRevision ? semesterSnapshot : []
    }

    var selectedSemester: ServerSemester? { semesters.first { $0.id == selectedSemesterID } }
    var modes: [WorkspaceCalendarMode] { semesters.isEmpty ? [.day, .week, .month] : WorkspaceCalendarMode.allCases }

    var range: ServerCalendarRange? {
        if let rangeOverride { return rangeOverride }
        if mode == .semester {
            guard let semester = selectedSemester, let start = semester.startDate, let end = semester.endDate else { return nil }
            return ServerCalendarRange(start: start, end: end)
        }
        let shortMode = YoungCalendarDisplayMode(rawValue: mode.rawValue)!
        let value = YoungCalendarDate.range(for: shortMode, date: referenceDate)
        guard let start = ProductCalendar.date(from: value.from), let end = ProductCalendar.date(from: value.to) else {
            return nil
        }
        return ServerCalendarRange(start: start, end: end)
    }

    var agendaDays: [WorkspaceCalendarDay] {
        guard let range else { return [] }
        let visibleEvents = events
        if mode == .week || mode == .day {
            return range.days.map { day in
                let next = YoungCalendarDate.calendar.date(byAdding: .day, value: 1, to: day)!
                return WorkspaceCalendarDay(date: day, events: visibleEvents.filter { event in
                    guard let at = event.at else { return false }
                    return at < next && (at >= day || (event.endsAt ?? at) > day)
                })
            }
        }
        let groups = Dictionary(grouping: visibleEvents.filter { $0.at != nil }) {
            max(YoungCalendarDate.dayStart($0.at!), range.start)
        }
        return groups.keys.sorted().map { WorkspaceCalendarDay(date: $0, events: groups[$0]!) }
    }

    func navigate(_ amount: Int) {
        if mode == .semester {
            guard let index = semesters.firstIndex(where: { $0.id == selectedSemesterID }),
                  semesters.indices.contains(index - amount) else { return }
            selectedSemesterID = semesters[index - amount].id
        } else {
            referenceDate = YoungCalendarDate.advance(referenceDate,
                mode: YoungCalendarDisplayMode(rawValue: mode.rawValue)!, amount: amount)
        }
    }

    func selectToday(_ today: Date = Date()) {
        referenceDate = today
        if mode == .semester {
            selectedSemesterID = semesterID(containing: today)
            if selectedSemesterID == nil { mode = .week }
        }
    }

    /// Catalog term timestamps can represent 08:00 on an inclusive campus day.
    private func semesterID(containing date: Date) -> Int? {
        let day = YoungCalendarDate.dayStart(date)
        return semesters.first {
            guard let start = $0.startDate, let end = $0.endDate else { return false }
            return YoungCalendarDate.dayStart(start) <= day && day <= YoungCalendarDate.dayStart(end)
        }?.id
    }

    func loadSemesters(refreshEvents: Bool = false) async {
        guard !Task.isCancelled else { return }
        semesterGeneration += 1
        let requestGeneration = semesterGeneration
        let previousGeneration = generation
        let previous = snapshotKey
        let revision = client.sessionRevision
        if semesterRevision != revision { semesterSnapshot = []; semesterRevision = revision }
        semesterError = nil
        guard client.isAuthenticated else { return }
        do {
            let subscriptions = try await client.fetchLearningSubscriptions(expectedRevision: revision)
            guard requestGeneration == semesterGeneration, revision == client.sessionRevision,
                  !Task.isCancelled else { return }
            var ids = Set<Int>()
            semesterSnapshot = subscriptions.compactMap(\.semester).filter {
                guard let start = $0.startDate, let end = $0.endDate, start <= end else { return false }
                return ids.insert($0.id).inserted
            }.sorted { $0.startDate! > $1.startDate! }
            if !semesters.contains(where: { $0.id == selectedSemesterID }) {
                selectedSemesterID = semesterID(containing: referenceDate) ?? semesters.first?.id
            }
            if semesters.isEmpty && mode == .semester { mode = .week }
        } catch {
            guard requestGeneration == semesterGeneration, revision == client.sessionRevision,
                  !Task.isCancelled else { return }
            semesterError = error.localizedDescription
        }
        // The view's task already starts a read when the selected period changes.
        guard refreshEvents, previousGeneration == generation, previous == snapshotKey else { return }
        await load()
    }

    func load() async {
        guard !Task.isCancelled else { return }
        generation += 1
        let requestGeneration = generation
        let key = snapshotKey
        if key != loadedRequest {
            snapshot = []
            loadedRequest = nil
        }
        error = nil
        isLoading = client.isAuthenticated
        guard client.isAuthenticated else {
            snapshot = []
            return
        }
        guard let range = key.range else { isLoading = false; return }
        defer {
            if requestGeneration == generation {
                isLoading = false
                if key.revision != client.sessionRevision {
                    snapshot = []
                    loadedRequest = nil
                }
            }
        }
        do {
            var result: [ServerPersonalCalendarEvent] = []
            var ids = Set<String>()
            for window in range.requestWindows {
                let page = try await client.fetchPersonalCalendarEvents(
                    dateFrom: window.from, dateTo: window.to, expectedRevision: key.revision
                )
                guard requestGeneration == generation, key == snapshotKey, !Task.isCancelled else { return }
                result.append(contentsOf: page.filter { ids.insert($0.id).inserted })
            }
            result.sort { ($0.at ?? .distantFuture, $0.id) < ($1.at ?? .distantFuture, $1.id) }
            guard requestGeneration == generation, key == snapshotKey, !Task.isCancelled else { return }
            snapshot = result
            loadedRequest = key
        } catch is CancellationError {
            return
        } catch {
            guard requestGeneration == generation, key == snapshotKey, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}
