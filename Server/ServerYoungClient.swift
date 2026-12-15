//
//  ServerYoungClient.swift
//  Life@USTC
//
//  Client helpers for public Second Classroom and private workspace APIs.
//

import Foundation
import LifeClientCore

extension ServerClient {
    private func fetchAllPages<T: Codable>(
        _ load: (Int, Int) async throws -> PaginatedResponse<T>
    ) async throws -> [T] {
        var page = 1
        var values: [T] = []

        while true {
            let response = try await load(page, 100)
            values.append(contentsOf: response.data)

            if response.pagination.page >= response.pagination.totalPages {
                return values
            }

            let nextPage = response.pagination.page + 1
            guard nextPage > page else {
                throw ServerError.serverError("Invalid pagination response")
            }
            page = nextPage
        }
    }

    // MARK: - Public catalog

    func fetchYoungEvents(_ query: YoungEventQuery = .init()) async throws -> [ServerYoungEvent] {
        let page = try await fetchYoungEventsPage(query)
        return page.data
    }

    func fetchYoungEventsBatch(_ query: YoungEventQuery, page: Int) async throws -> ServerYoungEventsPage {
        try await request(.listYoungEvents(query: query, page: page, pageSize: 100))
    }

    func fetchYoungEventsPage(_ query: YoungEventQuery = .init()) async throws -> ServerYoungEventsPage {
        var page = 1
        let firstResponse: ServerYoungEventsPage = try await request(
            .listYoungEvents(query: query, page: page, pageSize: 100)
        )
        var events = firstResponse.data
        while page < firstResponse.pagination.totalPages {
            page += 1
            let next: ServerYoungEventsPage = try await request(
                .listYoungEvents(query: query, page: page, pageSize: 100)
            )
            events.append(contentsOf: next.data)
        }
        return ServerYoungEventsPage(
            data: events,
            pagination: firstResponse.pagination,
            meta: firstResponse.meta
        )
    }

    func fetchYoungEvent(youngId: String) async throws -> ServerYoungEvent {
        do {
            return try await request(.getYoungEvent(youngId: youngId))
        } catch ServerError.notFound {
            return try await request(.getYoungEvent(youngId: youngId, legacy: true))
        }
    }

    func fetchYoungOrganizers(search: String? = nil) async throws -> [ServerYoungOrganizer] {
        try await fetchAllPages { page, pageSize in
            try await request(
                .listYoungOrganizers(search: search, page: page, pageSize: pageSize)
            )
        }
    }

    func fetchYoungOrganizer(organizerId: String) async throws -> ServerYoungOrganizer {
        try await request(.getYoungOrganizer(organizerId: organizerId))
    }

    // MARK: - Event subscriptions

    func fetchYoungEventSubscriptions() async throws -> [ServerYoungEventSubscription] {
        try await fetchAllPages { page, pageSize in
            try await request(
                .listYoungEventSubscriptions(page: page, pageSize: pageSize, unread: nil)
            )
        }
    }

    func fetchYoungEventSubscription(
        youngId: String, expectedRevision: UUID
    ) async throws -> ServerYoungEventSubscriptionState {
        try await request(.getYoungEventSubscription(youngId: youngId), expectedRevision: expectedRevision)
    }

    func updateYoungEventSubscription(
        youngId: String,
        subscribed: Bool,
        remindSignup: Bool,
        remindDeadline: Bool,
        remindStart: Bool,
        expectedRevision: UUID? = nil
    ) async throws -> ServerYoungEventSubscriptionState {
        let revision = expectedRevision ?? sessionRevision
        let response: ServerYoungEventSubscriptionState = try await request(
            .updateYoungEventSubscription(
                youngId: youngId,
                YoungEventSubscriptionRequest(
                    subscribed: subscribed,
                    remindSignup: remindSignup,
                    remindDeadline: remindDeadline,
                    remindStart: remindStart
                )
            ), expectedRevision: revision
        )
        try await notifyYoungChange(.serverSubscriptionsDidChange, revision: revision)
        return response
    }

    // MARK: - Organizer subscriptions

    func fetchYoungOrganizerSubscriptions() async throws -> [ServerYoungOrganizerSubscription] {
        try await fetchAllPages { page, pageSize in
            try await request(
                .listYoungOrganizerSubscriptions(page: page, pageSize: pageSize, unread: nil)
            )
        }
    }

    func fetchYoungOrganizerSubscription(
        organizerId: String, expectedRevision: UUID
    ) async throws -> ServerYoungOrganizerSubscriptionState? {
        let isSchoolOrganizer = organizerId.hasPrefix("school:")
        let header = isSchoolOrganizer ? "X-Life-USTC-School-Organizer-Favorites" : nil
        do {
            let response: (value: ServerYoungOrganizerSubscriptionState, headerValue: String?) = try await requestWithHeader(
                .getYoungOrganizerSubscription(organizerId: organizerId),
                expectedRevision: expectedRevision, responseHeader: header
            )
            guard !isSchoolOrganizer || response.headerValue == "1" else { return nil }
            guard response.value.organizerId == organizerId else {
                throw ServerError.serverError("The server returned a different organizer.".localized)
            }
            return response.value
        } catch ServerError.notFound where isSchoolOrganizer {
            return nil
        }
    }

    func updateYoungOrganizerSubscription(
        organizerId: String,
        subscribed: Bool,
        expectedRevision: UUID? = nil
    ) async throws -> ServerYoungOrganizerSubscriptionState {
        let revision = expectedRevision ?? sessionRevision
        let response: ServerYoungOrganizerSubscriptionState = try await request(
            .updateYoungOrganizerSubscription(
                organizerId: organizerId,
                YoungOrganizerSubscriptionRequest(subscribed: subscribed)
            ), expectedRevision: revision
        )
        guard response.organizerId == organizerId, response.subscribed == subscribed else {
            throw ServerError.serverError("The server didn’t confirm the organizer follow change.".localized)
        }
        try await notifyYoungChange(.serverSubscriptionsDidChange, revision: revision)
        return response
    }

    // MARK: - Notifications

    func fetchYoungNotifications(unread: Bool? = nil) async throws -> [ServerYoungNotification] {
        try await fetchAllPages { page, pageSize in
            try await request(
                .listYoungNotifications(page: page, pageSize: pageSize, unread: unread)
            )
        }
    }

    func markYoungNotificationRead(id: String, expectedRevision: UUID? = nil) async throws -> ServerYoungNotificationRead {
        let revision = expectedRevision ?? sessionRevision
        let response: ServerYoungNotificationRead = try await request(.markYoungNotificationRead(id: id), expectedRevision: revision)
        guard response.id == id, response.success else {
            throw ServerError.serverError("Unable to mark this reminder as read.".localized)
        }
        try await notifyYoungChange(.serverWorkspaceDidChange, revision: revision)
        return response
    }

    private func notifyYoungChange(_ name: Notification.Name, revision: UUID) async throws {
        try await MainActor.run {
            try Task.checkCancellation()
            guard revision == sessionRevision else { throw CancellationError() }
            NotificationCenter.default.post(name: name, object: nil)
        }
    }

    // MARK: - Community comments

    func fetchComments(
        targetType: String,
        targetId: String? = nil,
        youngId: String? = nil,
        sectionId: Int? = nil,
        teacherId: Int? = nil,
        sectionJwId: Int? = nil,
        courseJwId: Int? = nil,
        homeworkId: String? = nil,
        sectionTeacherId: Int? = nil,
        expectedRevision: UUID? = nil
    ) async throws -> ServerCommentListResponse {
        let revision = expectedRevision ?? sessionRevision
        func load(_ page: Int) async throws -> ServerCommentListResponse {
            try Task.checkCancellation()
            let response: ServerCommentListResponse = try await request(
                .listComments(targetType: targetType, targetId: targetId, youngId: youngId,
                              sectionId: sectionId, teacherId: teacherId, page: page, pageSize: 100,
                              sectionJwId: sectionJwId, courseJwId: courseJwId,
                              homeworkId: homeworkId, sectionTeacherId: sectionTeacherId),
                expectedRevision: revision
            )
            try Task.checkCancellation()
            guard revision == sessionRevision else { throw CancellationError() }
            guard response.pagination.page == page else {
                throw ServerError.serverError("Invalid pagination response")
            }
            return response
        }
        let first = try await load(1)
        var comments = first.data
        var page = 1
        var totalPages = first.pagination.totalPages
        while page < totalPages {
            page += 1
            let response = try await load(page)
            comments.append(contentsOf: response.data)
            totalPages = response.pagination.totalPages
        }
        return ServerCommentListResponse(data: comments, pagination: first.pagination, meta: first.meta)
    }

    func fetchCommentReplies(
        id: String,
        cursor: String? = nil,
        pageSize: Int? = 20
    ) async throws -> ServerCommentRepliesResponse {
        try await request(
            .listCommentReplies(id: id, cursor: cursor, pageSize: pageSize)
        )
    }
}
