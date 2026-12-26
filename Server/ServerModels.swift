//
//  ServerModels.swift
//  Life@USTC
//
//  Created on 2026/4/17.
//

import Foundation

// MARK: - Common

struct ServerErrorResponse: Codable {
    let error: String
    let reason: String?
}

struct PaginatedResponse<T: Codable>: Codable {
    let data: [T]
    let pagination: PaginationInfo
}

struct PaginationInfo: Codable {
    let page: Int
    let pageSize: Int
    let total: Int
    let totalPages: Int
}

struct SuccessResponse: Codable {
    let success: Bool
}

struct IDResponse: Codable {
    let id: String
}

// MARK: - Auth / User

struct ServerUser: Codable, Identifiable {
    let id: String
    let email: String?
    let name: String?
    let image: String?
    let username: String?
    let isAdmin: Bool?
}

struct OAuthTokenResponse: Codable {
    let accessToken: String
    let tokenType: String
    let expiresIn: Int?
    let refreshToken: String?
    let scope: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
        case scope
    }
}

// MARK: - Semester

struct ServerSemester: Codable, Identifiable {
    let id: Int
    let jwId: Int?
    let code: String
    let nameCn: String
    let startDate: Date?
    let endDate: Date?
}

// MARK: - Section / Course

struct ServerSection: Codable, Identifiable {
    let id: Int
    let code: String
    let semesterId: Int?
    let courseId: Int
}

struct MatchCodesRequest: Encodable {
    let codes: [String]
    let semesterId: Int?
}

struct MatchCodesResponse: Codable {
    let semester: MatchedSemester
    let matchedCodes: [String]
    let unmatchedCodes: [String]
    let sections: [ServerSection]
    let total: Int
}

struct MatchedSemester: Codable {
    let id: Int
    let nameCn: String?
    let code: String?
}

// MARK: - Calendar Subscription

struct CalendarSubscription: Codable {
    let userId: String
    let sections: [ServerSubscribedSection]
    let calendarPath: String?
    let calendarUrl: String?
    let note: String?
}

struct CalendarSubscriptionResponse: Codable {
    let subscription: CalendarSubscription?
}

enum ServerSubscriptionKind: String, Codable {
    case regular
    case auditor
    case teachingAssistant = "teaching_assistant"
}

struct ServerSubscribedSection: Codable, Identifiable {
    let id: Int
    let jwId: Int
    let code: String
    let kind: ServerSubscriptionKind
    let retiredAt: Date?
}

struct ImportSubscriptionsResponse: Codable {
    let success: Bool
    let semester: MatchedSemester
    let matchedCodes: [String]
    let unmatchedCodes: [String]
    let ambiguousCodes: [String]
    let sections: [ServerSectionSummary]
    let addedCount: Int
    let alreadySubscribedCount: Int
    let subscription: CalendarSubscription?
}

// MARK: - Homework

struct ServerHomeworkCreator: Codable {
    let id: String
    let name: String?
    let username: String?
    let image: String?
}

struct ServerDescription: Codable {
    let id: String
    let content: String
}

struct ServerHomeworkCompletion: Codable {
    let completedAt: Date
}

struct ServerHomework: Codable, Identifiable {
    let id: String
    let sectionId: Int
    let title: String
    let isMajor: Bool
    let requiresTeam: Bool
    let completionRequired: Bool
    let publishedAt: Date?
    let submissionStartAt: Date?
    let submissionDueAt: Date?
    let createdAt: Date
    let updatedAt: Date
    let deletedAt: Date?
    let description: ServerDescription?
    let createdBy: ServerHomeworkCreator?
    let completion: ServerHomeworkCompletion?
    let commentCount: Int?
    let section: ServerWorkspaceSection?
    let createdById: String?
    let updatedById: String?
    let deletedById: String?
    let updatedBy: ServerHomeworkCreator?
    let deletedBy: ServerHomeworkCreator?

    func isPending(at date: Date = Date()) -> Bool {
        guard completion == nil else { return false }
        guard !completionRequired, let dueAt = submissionDueAt else { return true }
        return dueAt > date
    }
}

struct ServerHomeworkViewer: Codable {
    let userId: String?
    let isAdmin: Bool
    let isAuthenticated: Bool?
    let isSuspended: Bool?
    let suspensionReason: String?
    let suspensionExpiresAt: Date?
}

struct ServerHomeworkListResponse: Codable {
    let data: [ServerHomework]
    let pagination: PaginationInfo
    let meta: ServerHomeworkListMeta
}

struct ServerHomeworkListMeta: Codable {
    let viewer: ServerHomeworkViewer
}

struct ServerHomeworkDetailResponse: Codable {
    let homework: ServerHomework
    let auditLogs: [ServerHomeworkAuditLog]?
}

struct HomeworkCompletionRequest: Encodable {
    let completed: Bool
}

struct HomeworkCompletionResponse: Codable {
    let completed: Bool
    let completedAt: Date?
}

struct CreateHomeworkRequest: Encodable {
    var sectionId: Int? = nil
    var sectionJwId: Int? = nil
    let title: String
    let description: String?
    let publishedAt: String?
    let submissionStartAt: String?
    let submissionDueAt: String?
    let isMajor: Bool?
    let requiresTeam: Bool?
}

struct UpdateHomeworkRequest: Encodable {
    var title: String? = nil
    var description: ServerPatchValue<String> = .unchanged
    var publishedAt: ServerPatchValue<String> = .unchanged
    var submissionStartAt: ServerPatchValue<String> = .unchanged
    var submissionDueAt: ServerPatchValue<String> = .unchanged
    var isMajor: Bool? = nil
    var requiresTeam: Bool? = nil

    enum CodingKeys: String, CodingKey {
        case title, description, publishedAt, submissionStartAt, submissionDueAt, isMajor, requiresTeam
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(title, forKey: .title)
        try description.encode(to: &container, forKey: .description)
        try publishedAt.encode(to: &container, forKey: .publishedAt)
        try submissionStartAt.encode(to: &container, forKey: .submissionStartAt)
        try submissionDueAt.encode(to: &container, forKey: .submissionDueAt)
        try container.encodeIfPresent(isMajor, forKey: .isMajor)
        try container.encodeIfPresent(requiresTeam, forKey: .requiresTeam)
    }
}

// MARK: - Todo

enum TodoPriority: String, Codable, CaseIterable {
    case low
    case medium
    case high

    var displayName: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    var iconName: String {
        switch self {
        case .low: "arrow.down"
        case .medium: "minus"
        case .high: "arrow.up"
        }
    }
}

struct ServerTodo: Codable, Identifiable {
    let id: String
    let title: String
    let content: String?
    let priority: TodoPriority
    let completed: Bool
    let dueAt: Date?
    let createdAt: Date
    let updatedAt: Date
}

struct ServerTodoListResponse: Codable {
    let todos: [ServerTodo]
}

struct CreateTodoRequest: Encodable {
    let title: String
    let content: String?
    let priority: String?
    let dueAt: String?
}

enum ServerPatchValue<Value: Encodable> {
    case unchanged
    case null
    case value(Value)

    func encode<Key: CodingKey>(to container: inout KeyedEncodingContainer<Key>, forKey key: Key) throws {
        switch self {
        case .unchanged: break
        case .null: try container.encodeNil(forKey: key)
        case .value(let value): try container.encode(value, forKey: key)
        }
    }
}

struct UpdateTodoRequest: Encodable {
    let title: String?
    let content: ServerPatchValue<String>
    let priority: String?
    let dueAt: ServerPatchValue<String>
    let completed: Bool?

    init(
        title: String? = nil,
        content: ServerPatchValue<String> = .unchanged,
        priority: String? = nil,
        dueAt: ServerPatchValue<String> = .unchanged,
        completed: Bool? = nil
    ) {
        self.title = title
        self.content = content
        self.priority = priority
        self.dueAt = dueAt
        self.completed = completed
    }

    enum CodingKeys: String, CodingKey { case title, content, priority, dueAt, completed }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(title, forKey: .title)
        try content.encode(to: &container, forKey: .content)
        try container.encodeIfPresent(priority, forKey: .priority)
        try dueAt.encode(to: &container, forKey: .dueAt)
        try container.encodeIfPresent(completed, forKey: .completed)
    }
}

// MARK: - Comment

struct ServerCommentAuthor: Codable {
    let id: String?
    let name: String?
    let username: String?
    let image: String?
    let isUstcVerified: Bool?
    let isAdmin: Bool?
    let isGuest: Bool?
}

struct ServerCommentReaction: Codable {
    let type: String
    let count: Int
    let viewerHasReacted: Bool

    var hasReacted: Bool { viewerHasReacted }
}

struct ServerCommentAttachment: Codable, Identifiable {
    let id: String
    let uploadId: String
    let filename: String
    let url: String
    let contentType: String?
    let size: Int
}

struct ServerComment: Codable, Identifiable {
    let id: String
    let body: String
    let renderedBody: String?
    let visibility: String
    let status: String?
    let isAnonymous: Bool
    let authorHidden: Bool?
    let isAuthor: Bool?
    let isAncestryPlaceholder: Bool?
    let createdAt: Date
    let updatedAt: Date
    let author: ServerCommentAuthor?
    let parentId: String?
    let rootId: String?
    let replies: [ServerComment]?
    let repliesNextCursor: String?
    let attachments: [ServerCommentAttachment]?
    let reactions: [ServerCommentReaction]
    let canReact: Bool?
    let canReply: Bool?
    let canEdit: Bool?
    let canDelete: Bool?
    let canModerate: Bool?

    var children: [ServerComment]? { replies }

    func replacingReplies(
        _ replies: [ServerComment],
        nextCursor: String?
    ) -> ServerComment {
        ServerComment(
            id: id,
            body: body,
            renderedBody: renderedBody,
            visibility: visibility,
            status: status,
            isAnonymous: isAnonymous,
            authorHidden: authorHidden,
            isAuthor: isAuthor,
            isAncestryPlaceholder: isAncestryPlaceholder,
            createdAt: createdAt,
            updatedAt: updatedAt,
            author: author,
            parentId: parentId,
            rootId: rootId,
            replies: replies,
            repliesNextCursor: nextCursor,
            attachments: attachments,
            reactions: reactions,
            canReact: canReact,
            canReply: canReply,
            canEdit: canEdit,
            canDelete: canDelete,
            canModerate: canModerate
        )
    }
}

struct ServerCommentListResponse: Codable {
    let data: [ServerComment]
    let pagination: PaginationInfo
    let meta: ServerCommentListMeta

    var comments: [ServerComment] { data }
    var hiddenCount: Int { meta.hiddenCount }
    var viewer: ServerCommentViewer { meta.viewer }
}

struct ServerCommentUpdateResponse: Codable {
    let success: Bool
    let comment: ServerComment
}

struct ServerCommentViewer: Codable {
    let userId: String?
    let name: String?
    let image: String?
    let isAdmin: Bool
    let isAuthenticated: Bool
    let isSuspended: Bool
    let suspensionReason: String?
    let suspensionExpiresAt: Date?
}

struct ServerCommentTarget: Codable {
    let type: String
    let targetId: String?
    let youngId: String?
    let youngEventId: Int?
    let youngEventName: String?

    enum CodingKeys: String, CodingKey {
        case type, targetId, youngId, youngEventId, youngEventName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        type = try container.decode(String.self, forKey: .type)
        if let value = try? container.decode(String.self, forKey: .targetId) {
            targetId = value
        } else if let value = try? container.decode(Int.self, forKey: .targetId) {
            targetId = String(value)
        } else {
            targetId = nil
        }
        youngId = try container.decodeIfPresent(String.self, forKey: .youngId)
        youngEventId = try container.decodeIfPresent(Int.self, forKey: .youngEventId)
        youngEventName = try container.decodeIfPresent(String.self, forKey: .youngEventName)
    }
}

struct ServerCommentListMeta: Codable {
    let hiddenCount: Int
    let viewer: ServerCommentViewer
    let target: ServerCommentTarget
}

struct ServerCommentRepliesResponse: Codable {
    let rootId: String
    let thread: [ServerComment]
    let nextCursor: String?
    let viewer: ServerCommentViewer
}

struct CreateCommentRequest: Encodable {
    let targetType: String
    let targetId: String?
    let youngId: String?
    let sectionId: Int?
    let teacherId: Int?
    let sectionJwId: Int?
    let courseJwId: Int?
    let homeworkId: String?
    let sectionTeacherId: Int?
    let body: String
    let visibility: String?
    let isAnonymous: Bool?
    let parentId: String?
    let attachmentIds: [String]?

    init(
        targetType: String,
        targetId: String? = nil,
        youngId: String? = nil,
        sectionId: Int? = nil,
        teacherId: Int? = nil,
        sectionJwId: Int? = nil,
        courseJwId: Int? = nil,
        homeworkId: String? = nil,
        sectionTeacherId: Int? = nil,
        body: String,
        visibility: String? = nil,
        isAnonymous: Bool? = nil,
        parentId: String? = nil,
        attachmentIds: [String]? = nil
    ) {
        self.targetType = targetType
        self.targetId = targetId
        self.youngId = youngId
        self.sectionId = sectionId
        self.teacherId = teacherId
        self.sectionJwId = sectionJwId
        self.courseJwId = courseJwId
        self.homeworkId = homeworkId
        self.sectionTeacherId = sectionTeacherId
        self.body = body
        self.visibility = visibility
        self.isAnonymous = isAnonymous
        self.parentId = parentId
        self.attachmentIds = attachmentIds
    }

    enum CodingKeys: String, CodingKey {
        case targetType, targetId, youngId, sectionId, teacherId
        case sectionJwId, courseJwId, homeworkId, sectionTeacherId
        case body, visibility, isAnonymous, parentId, attachmentIds
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(targetType, forKey: .targetType)
        try container.encodeIfPresent(targetId, forKey: .targetId)
        try container.encodeIfPresent(youngId, forKey: .youngId)
        try container.encodeIfPresent(sectionId, forKey: .sectionId)
        try container.encodeIfPresent(teacherId, forKey: .teacherId)
        try container.encodeIfPresent(sectionJwId, forKey: .sectionJwId)
        try container.encodeIfPresent(courseJwId, forKey: .courseJwId)
        try container.encodeIfPresent(homeworkId, forKey: .homeworkId)
        try container.encodeIfPresent(sectionTeacherId, forKey: .sectionTeacherId)
        try container.encode(body, forKey: .body)
        try container.encodeIfPresent(visibility, forKey: .visibility)
        try container.encodeIfPresent(isAnonymous, forKey: .isAnonymous)
        try container.encodeIfPresent(parentId, forKey: .parentId)
        try container.encodeIfPresent(attachmentIds, forKey: .attachmentIds)
    }
}

struct UpdateCommentRequest: Encodable {
    let body: String
    let visibility: String?
    let isAnonymous: Bool?
    let attachmentIds: [String]?

    init(
        body: String,
        visibility: String? = nil,
        isAnonymous: Bool? = nil,
        attachmentIds: [String]? = nil
    ) {
        self.body = body
        self.visibility = visibility
        self.isAnonymous = isAnonymous
        self.attachmentIds = attachmentIds
    }

    enum CodingKeys: String, CodingKey {
        case body, visibility, isAnonymous, attachmentIds
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(body, forKey: .body)
        try container.encodeIfPresent(visibility, forKey: .visibility)
        try container.encodeIfPresent(isAnonymous, forKey: .isAnonymous)
        try container.encodeIfPresent(attachmentIds, forKey: .attachmentIds)
    }
}

struct CommentReactionRequest: Encodable {
    let type: String
}

// MARK: - Bus

struct ServerBusCampus: Codable, Identifiable {
    let id: Int
    let nameCn: String
    let nameEn: String?
    let latitude: Double
    let longitude: Double
    let namePrimary: String?
    let nameSecondary: String?
}

struct ServerBusRoute: Codable, Identifiable {
    let id: Int
    let nameCn: String?
    let nameEn: String?
    let descriptionPrimary: String?
    let descriptionSecondary: String?
    let stops: [ServerBusStop]
}

struct ServerBusStop: Codable {
    let stopOrder: Int
    let campus: ServerBusCampus
}

struct ServerBusStopTime: Codable {
    let stopOrder: Int
    let campusId: Int?
    let campusName: String?
    let time: String?
    let minutesSinceMidnight: Int?
    let isPassThrough: Bool?
    var estimated: Bool? = nil
}

struct ServerBusTrip: Codable, Identifiable {
    let id: Int
    let routeId: Int
    let dayType: ServerBusDayType
    let position: Int
    let stopTimes: [ServerBusStopTime]
    let departureTime: String?
    let departureMinutes: Int?
    let arrivalTime: String?
    let arrivalMinutes: Int?
    var serviceInfo: ServerBusTripInfo? = nil
}

enum ServerBusDayType: String, Codable, CaseIterable {
    case weekday
    case saturday
    case sunday
}

struct ServerBusNotice: Codable {
    let message: String?
    let url: String?
}

struct ServerBusResponse: Codable {
    let locale: String?
    let campuses: [ServerBusCampus]
    let routes: [ServerBusRoute]
    let trips: [ServerBusTrip]
    let notice: ServerBusNotice?
}

// MARK: - Metadata

struct ServerMetadataResponse: Codable {
    let educationLevels: [MetadataItem]?
    let courseCategories: [MetadataItem]?
    let classTypes: [MetadataItem]?
    let campuses: [ServerCampus]?
}

struct MetadataItem: Codable, Identifiable {
    let id: Int
    let nameCn: String
    let nameEn: String?
}

struct ServerCampus: Codable, Identifiable {
    let id: Int
    let nameCn: String
    let nameEn: String?
}

// MARK: - Upload

struct ServerUpload: Codable, Identifiable {
    let id: String
    let key: String
    let filename: String
    let size: Int
    let createdAt: Date
}

struct ServerUploadListResponse: Codable {
    let data: [ServerUpload]
    let pagination: PaginationInfo
    let meta: ServerUploadQuota
}

struct ServerUploadQuota: Codable {
    let maxFileSizeBytes: Int
    let quotaBytes: Int
    let usedBytes: Int
}

struct CreateUploadRequest: Encodable {
    let filename: String
    let contentType: String?
    let size: Int
}

struct CreateUploadResponse: Codable {
    let key: String
    let url: String
    let maxFileSizeBytes: Int
    let quotaBytes: Int
    let usedBytes: Int
}
