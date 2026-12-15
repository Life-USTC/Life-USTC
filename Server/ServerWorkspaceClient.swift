import Foundation

extension Notification.Name {
    static let serverWorkspaceDidChange = Notification.Name("serverWorkspaceDidChange")
}

extension ServerError {
    static var incompleteExamSnapshot: ServerError {
        .serverError(NSLocalizedString("Couldn’t load all exams. Try again.", comment: "Incomplete exam snapshot"))
    }

    static var incompleteCalendarSnapshot: ServerError {
        .serverError(NSLocalizedString("Couldn’t load all calendar events. Try again.", comment: "Incomplete calendar"))
    }
}

private extension ServerTodoPageResponse {
    // A truncated legacy list cannot establish that the requested item was deleted.
    func isCompletePage(of first: PaginationInfo) -> Bool {
        let total = pagination.total
        let size = pagination.pageSize
        guard total == first.total, total >= 0, size == first.pageSize, (1...100).contains(size) else { return false }
        if total == 0 { return data.isEmpty && pagination.page == 1 && (0...1).contains(pagination.totalPages) }
        let pages = 1 + (total - 1) / size
        guard pagination.totalPages == pages, (1...pages).contains(pagination.page) else { return false }
        return data.count == min(size, total - (pagination.page - 1) * size)
    }
}

extension ServerClient {
    private func notifyWorkspaceChanged(revision: UUID) async throws {
        try await MainActor.run {
            try checkWorkspaceRead(revision: revision)
            NotificationCenter.default.post(name: .serverWorkspaceDidChange, object: nil)
        }
    }

    private func checkWorkspaceRead(revision: UUID) throws {
        try Task.checkCancellation()
        guard revision == sessionRevision else { throw CancellationError() }
    }

    private func collectWorkspacePages<Value: Codable>(
        pageSize: Int, expectedRevision: UUID? = nil,
        load: (Int, Int) async throws -> PaginatedResponse<Value>
    ) async throws -> [Value] {
        let revision = expectedRevision ?? sessionRevision
        var page = 1
        var values: [Value] = []
        while true {
            try checkWorkspaceRead(revision: revision)
            let response = try await load(page, pageSize)
            try checkWorkspaceRead(revision: revision)
            guard response.pagination.page == page else {
                throw ServerError.serverError("Invalid pagination response")
            }
            values.append(contentsOf: response.data)
            guard page < response.pagination.totalPages else { return values }
            page += 1
        }
    }

    func fetchTodosPage(
        page: Int = 1, pageSize: Int = 100, filters: ServerTodoFilters = .init(),
        expectedRevision: UUID? = nil
    ) async throws -> ServerTodoPageResponse {
        try await request(.listTodosPage(page: page, pageSize: pageSize, filters: filters),
                          expectedRevision: expectedRevision ?? sessionRevision)
    }

    func fetchTodo(id: String, expectedRevision: UUID) async throws -> ServerTodo? {
        try checkWorkspaceRead(revision: expectedRevision)
        do {
            let todo: ServerTodo = try await request(.getTodo(id: id), expectedRevision: expectedRevision)
            try checkWorkspaceRead(revision: expectedRevision)
            guard todo.id == id else {
                throw ServerError.serverError(String(localized: "Couldn’t load this todo. Try again."))
            }
            return todo
        } catch ServerError.notFound {
            try checkWorkspaceRead(revision: expectedRevision)
            return nil
        } catch ServerError.methodNotAllowed {
            // Prior servers allowed only PATCH and DELETE on the item route.
            let result = try await readTodoPages(filters: .init(), matching: id, revision: expectedRevision)
            return result.todos.first
        }
    }

    func fetchAllTodos(
        filters: ServerTodoFilters = .init(), expectedRevision: UUID? = nil
    ) async throws -> ServerTodoCollection {
        try await readTodoPages(filters: filters, matching: nil, revision: expectedRevision ?? sessionRevision)
    }

    private func readTodoPages(
        filters: ServerTodoFilters, matching id: String?, revision: UUID
    ) async throws -> ServerTodoCollection {
        try checkWorkspaceRead(revision: revision)
        let first = try await fetchTodosPage(filters: filters, expectedRevision: revision)
        var page = 1
        var response = first
        var todos: [ServerTodo] = []
        var seenIDs = Set<String>()
        while true {
            try checkWorkspaceRead(revision: revision)
            guard response.pagination.page == page else { throw ServerError.serverError("Invalid pagination response") }
            if let id {
                guard response.isCompletePage(of: first.pagination),
                      response.data.allSatisfy({ seenIDs.insert($0.id).inserted }) else {
                    throw ServerError.serverError(String(localized: "Couldn’t load this todo. Try again."))
                }
                if let match = response.data.first(where: { $0.id == id }) {
                    todos = [match]
                    break
                }
            } else {
                todos.append(contentsOf: response.data)
            }
            guard page < response.pagination.totalPages else { break }
            page += 1
            response = try await fetchTodosPage(page: page, filters: filters, expectedRevision: revision)
        }
        return ServerTodoCollection(counts: first.meta.counts, todos: todos)
    }

    func createTodo(_ input: CreateTodoRequest, expectedRevision: UUID? = nil) async throws -> String {
        let revision = expectedRevision ?? sessionRevision
        try checkWorkspaceRead(revision: revision)
        let response: IDResponse = try await request(.createTodo(input), expectedRevision: revision)
        try await notifyWorkspaceChanged(revision: revision)
        return response.id
    }

    func updateTodo(id: String, request input: UpdateTodoRequest, expectedRevision: UUID? = nil) async throws -> ServerTodo {
        let revision = expectedRevision ?? sessionRevision
        try checkWorkspaceRead(revision: revision)
        let response: ServerTodoUpdateResponse = try await request(.updateTodo(id: id, input), expectedRevision: revision)
        try await notifyWorkspaceChanged(revision: revision)
        return response.todo
    }

    func deleteTodo(id: String, expectedRevision: UUID? = nil) async throws {
        let revision = expectedRevision ?? sessionRevision
        try checkWorkspaceRead(revision: revision)
        let _: SuccessResponse = try await request(.deleteTodo(id: id), expectedRevision: revision)
        try await notifyWorkspaceChanged(revision: revision)
    }

    func fetchSubscribedHomeworksPage(
        page: Int = 1, pageSize: Int = 50
    ) async throws -> PaginatedResponse<ServerHomework> {
        guard (1...50).contains(pageSize) else {
            throw ServerError.badRequest("Homework pageSize must be between 1 and 50")
        }
        return try await request(.listSubscribedHomeworks(page: page, pageSize: pageSize))
    }

    func fetchAllSubscribedHomeworks() async throws -> [ServerHomework] {
        try await collectWorkspacePages(pageSize: 50) { page, pageSize in
            try await fetchSubscribedHomeworksPage(page: page, pageSize: pageSize)
        }
    }

    func setHomeworkCompletion(id: String, completed: Bool, expectedRevision: UUID? = nil) async throws -> HomeworkCompletionResponse {
        let revision = expectedRevision ?? sessionRevision
        try checkWorkspaceRead(revision: revision)
        let response: HomeworkCompletionResponse = try await request(
            .setHomeworkCompletion(id: id, HomeworkCompletionRequest(completed: completed)), expectedRevision: revision
        )
        try await notifyWorkspaceChanged(revision: revision)
        return response
    }

    func fetchSubscribedExamsPage(
        page: Int = 1, pageSize: Int = 100, filters: ServerExamFilters = .init(),
        expectedRevision: UUID? = nil
    ) async throws -> PaginatedResponse<ServerWorkspaceExam> {
        try await request(.listSubscribedExams(page: page, pageSize: pageSize, filters: filters),
                          expectedRevision: expectedRevision ?? sessionRevision)
    }

    func fetchAllSubscribedExams(
        filters: ServerExamFilters = .init(), expectedRevision: UUID? = nil
    ) async throws -> [ServerWorkspaceExam] {
        let revision = expectedRevision ?? sessionRevision
        return try await collectSnapshot(revision: revision, incomplete: .incompleteExamSnapshot) { page, pageSize in
            try await fetchSubscribedExamsPage(
                page: page, pageSize: pageSize, filters: filters, expectedRevision: revision
            )
        }
    }

    func fetchPersonalCalendarEvents(
        dateFrom: String, dateTo: String, expectedRevision: UUID
    ) async throws -> [ServerPersonalCalendarEvent] {
        try await collectSnapshot(revision: expectedRevision, incomplete: .incompleteCalendarSnapshot) { page, pageSize in
            let response: PaginatedResponse<ServerPersonalCalendarEvent> = try await request(
                .listCalendarEvents(dateFrom: dateFrom, dateTo: dateTo, page: page, pageSize: pageSize),
                expectedRevision: expectedRevision
            )
            guard response.data.allSatisfy({ !$0.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw ServerError.incompleteCalendarSnapshot
            }
            return response
        }
    }

    /// Reject shifted pages within one query. An event spanning adjacent
    /// calendar windows can legitimately occur once in each window.
    private func collectSnapshot<Value: Codable & Identifiable>(
        revision: UUID, incomplete: ServerError,
        load: (Int, Int) async throws -> PaginatedResponse<Value>
    ) async throws -> [Value] {
        var expectedTotal: Int?
        var seen: Set<Value.ID> = []
        return try await collectWorkspacePages(pageSize: 100, expectedRevision: revision) { page, pageSize in
            let response = try await load(page, pageSize)
            let info = response.pagination
            let pages = info.total > 0 ? 1 + (info.total - 1) / pageSize : 1
            guard info.page == page, info.pageSize == pageSize, pages <= 100_000, info.total >= seen.count,
                  info.totalPages == pages || (info.total == 0 && info.totalPages == 0),
                  expectedTotal == nil || expectedTotal == info.total,
                  response.data.count == min(pageSize, info.total - seen.count),
                  response.data.allSatisfy({ seen.insert($0.id).inserted }) else {
                throw incomplete
            }
            expectedTotal = info.total
            return response
        }
    }

    func fetchActionableOverview(atTime: Date? = nil, locale: String? = nil) async throws -> ServerActionableOverview {
        try await request(.actionableOverview(atTime: atTime.map { ISO8601DateFormatter().string(from: $0) }, locale: locale))
    }

    func fetchPersonalCalendarFeedURL() async throws -> URL? {
        let response: CalendarSubscriptionResponse = try await request(.getSubscriptions)
        guard let rawURL = response.subscription?.calendarUrl else { return nil }
        guard let url = URL(string: rawURL),
              let scheme = url.scheme, ["https", "http"].contains(scheme),
              url.host != nil else {
            throw ServerError.serverError("Invalid calendar feed URL")
        }
        return url
    }
}
