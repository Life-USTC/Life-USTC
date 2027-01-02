//
//  ServerClientTests.swift
//  Life-USTC-Tests
//
//  Tests for the Server SDK: request building, response parsing,
//  token management, and error handling.
//

import XCTest
@testable import Life_USTC

final class ServerClientTests: XCTestCase {
    var client: ServerClient!
    var tokenStore: MockTokenStore!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        tokenStore = MockTokenStore()

        let config = ServerClientConfiguration(
            baseURL: URL(string: "https://test.example.com")!,
            session: MockURLProtocol.mockSession(),
            tokenStore: tokenStore
        )
        client = ServerClient(configuration: config)
    }

    override func tearDown() {
        MockURLProtocol.reset()
        client = nil
        tokenStore = nil
        super.tearDown()
    }

    // MARK: - Request Building

    func testActivityHeaderFollowsSameOriginRedirectsOnly() {
        let origin = URL(string: "https://life.example/api")!
        for (destination, expected) in [
            ("https://life.example:443/api/current", "background" as String?),
            ("https://other.example/api/current", nil),
            ("https://life.example:8443/api/current", nil),
            ("http://life.example/api/current", nil),
        ] {
            var request = URLRequest(url: URL(string: destination)!)
            request.setValue("background", forHTTPHeaderField: "X-Life-Activity")
            let forwarded = ServerActivityRedirectDelegate.forwardedRequest(request, from: origin)
            XCTAssertEqual(forwarded.value(forHTTPHeaderField: "X-Life-Activity"), expected, destination)
            XCTAssertEqual(forwarded.url, request.url)
        }
    }

    func testEndpointBuildURLRequest_me() throws {
        let request = try ServerEndpoint.me.buildURLRequest(
            baseURL: URL(string: "https://test.example.com")!
        )
        XCTAssertEqual(request.url?.path, "/api/account/profile")
        XCTAssertEqual(request.httpMethod, "GET")
    }

    func testEndpointBuildURLRequest_listTodos() throws {
        let request = try ServerEndpoint.listTodos.buildURLRequest(
            baseURL: URL(string: "https://test.example.com")!
        )
        XCTAssertEqual(request.url?.path, "/api/workspace/todos")
        XCTAssertEqual(request.httpMethod, "GET")
    }

    func testEndpointBuildURLRequest_busScheduleWithQuery() throws {
        let request = try ServerEndpoint.busSchedule(
            versionKey: "2026-autumn"
        ).buildURLRequest(baseURL: URL(string: "https://test.example.com")!)

        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        XCTAssertEqual(components.path, "/api/catalog/bus")
        XCTAssertNotNil(components.queryItems)

        let queryDict = Dictionary(
            uniqueKeysWithValues: components.queryItems!.map { ($0.name, $0.value) }
        )
        XCTAssertEqual(queryDict["versionKey"], "2026-autumn")
    }

    func testEndpointBuildURLRequest_youngEventUsesYoungIdAndPublicPath() throws {
        let request = try ServerEndpoint.getYoungEvent(youngId: "event/中文")
            .buildURLRequest(baseURL: URL(string: "https://test.example.com")!)

        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        XCTAssertEqual(
            components.percentEncodedPath,
            "/api/catalog/young-events/by-id/event%2F%E4%B8%AD%E6%96%87"
        )
        XCTAssertEqual(request.httpMethod, "GET")
    }

    func testEndpointBuildURLRequest_youngCalendarUsesShanghaiRangeAndPagination() throws {
        let request = try ServerEndpoint.listYoungEvents(
            query: .init(dateFrom: "2026-09-14", dateTo: "2026-09-20", timeBasis: .activity),
            page: 2,
            pageSize: 100
        ).buildURLRequest(baseURL: URL(string: "https://test.example.com")!)

        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let query = Dictionary(uniqueKeysWithValues: components.queryItems!.map { ($0.name, $0.value) })
        XCTAssertEqual(components.path, "/api/catalog/young-events")
        XCTAssertEqual(query["dateFrom"], "2026-09-14")
        XCTAssertEqual(query["dateTo"], "2026-09-20")
        XCTAssertEqual(query["timeBasis"], "activity")
        XCTAssertEqual(query["page"], "2")
        XCTAssertEqual(query["pageSize"], "100")
    }

    func testEndpointBuildURLRequest_youngUnknownDateFilter() throws {
        let request = try ServerEndpoint.listYoungEvents(
            query: .init(organizerID: "org-42", dateUnknown: true, timeBasis: .registration),
            page: 1,
            pageSize: 100
        ).buildURLRequest(baseURL: URL(string: "https://test.example.com")!)

        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let query = Dictionary(uniqueKeysWithValues: components.queryItems!.map { ($0.name, $0.value) })
        XCTAssertEqual(query["dateUnknown"], "true")
        XCTAssertEqual(query["organizerId"], "org-42")
        XCTAssertEqual(query["timeBasis"], "registration")
        XCTAssertFalse(query.keys.contains("dateFrom"))
        XCTAssertFalse(query.keys.contains("dateTo"))
    }

    func testEndpointBuildURLRequest_youngSharedProjectionPreservesFalseAndOpaqueFilters() throws {
        let request = try ServerEndpoint.listYoungEvents(
            query: .init(search: "  Science & Art+夏  ", category: "Campus workshop", module: "智",
                         activityLevel: "校级", organizerID: "org/1?tag=a&b=中", active: false,
                         dateUnknown: false, timeBasis: .registration),
            page: 2,
            pageSize: 100
        ).buildURLRequest(baseURL: URL(string: "https://test.example.com")!)

        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        XCTAssertFalse(components.percentEncodedQuery!.contains("+"), "Form query decoding must preserve literal plus signs")
        let query = Dictionary(uniqueKeysWithValues: components.queryItems!.map { ($0.name, $0.value) })
        XCTAssertEqual(query, ["search": "Science & Art+夏", "category": "Campus workshop", "module": "智",
                               "activityLevel": "校级", "organizerId": "org/1?tag=a&b=中", "active": "false",
                               "dateUnknown": "false", "timeBasis": "registration", "page": "2", "pageSize": "100"])
    }

    func testEndpointBuildURLRequest_youngCommentUsesYoungId() throws {
        let request = try ServerEndpoint.listComments(
            targetType: "young-event",
            targetId: nil,
            youngId: "young-42",
            sectionId: nil,
            teacherId: nil,
            page: 1,
            pageSize: 100
        ).buildURLRequest(baseURL: URL(string: "https://test.example.com")!)

        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let query = Dictionary(uniqueKeysWithValues: components.queryItems!.map { ($0.name, $0.value) })
        XCTAssertEqual(components.path, "/api/community/comments")
        XCTAssertEqual(query["targetType"], "young-event")
        XCTAssertEqual(query["youngId"], "young-42")
    }

    func testEndpointBuildURLRequest_commentMutationsUseCommentPathAndMethods() throws {
        let update = try ServerEndpoint.updateComment(
            id: "comment/中文",
            UpdateCommentRequest(body: "Updated", visibility: "public", isAnonymous: false)
        ).buildURLRequest(baseURL: URL(string: "https://test.example.com")!)
        XCTAssertEqual(update.httpMethod, "PATCH")
        XCTAssertEqual(
            URLComponents(url: update.url!, resolvingAgainstBaseURL: false)?.percentEncodedPath,
            "/api/community/comments/comment%2F%E4%B8%AD%E6%96%87"
        )

        let delete = try ServerEndpoint.deleteComment(id: "comment-42")
            .buildURLRequest(baseURL: URL(string: "https://test.example.com")!)
        XCTAssertEqual(delete.httpMethod, "DELETE")
        XCTAssertEqual(delete.url?.path, "/api/community/comments/comment-42")
    }

    func testUpdateCommentRequestOmitsUnsetOptionalFields() throws {
        let data = try JSONEncoder().encode(UpdateCommentRequest(body: "Updated"))
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        XCTAssertEqual(object["body"] as? String, "Updated")
        XCTAssertNil(object["visibility"])
        XCTAssertNil(object["isAnonymous"])
        XCTAssertNil(object["attachmentIds"])
    }

    func testEndpointBuildURLRequest_commentRepliesUsesOpaqueCursor() throws {
        let request = try ServerEndpoint.listCommentReplies(
            id: "comment/中文",
            cursor: "cursor+/=",
            pageSize: 20
        ).buildURLRequest(baseURL: URL(string: "https://test.example.com")!)
        let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let query = Dictionary(uniqueKeysWithValues: components.queryItems!.map { ($0.name, $0.value) })

        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(
            components.percentEncodedPath,
            "/api/community/comments/comment%2F%E4%B8%AD%E6%96%87/replies"
        )
        XCTAssertEqual(query["cursor"], "cursor+/=")
        XCTAssertEqual(query["pageSize"], "20")
    }

    // MARK: - Response Decoding

    func testDecodeServerUser() async throws {
        let json: [String: Any] = [
            "id": "user-123",
            "email": "test@example.com",
            "name": "Test User",
            "image": NSNull(),
            "username": "testuser",
            "isAdmin": false,
        ]

        MockURLProtocol.stubJSON(json)
        tokenStore.accessToken = "fake-token"

        let user: ServerUser = try await client.request(.me)
        XCTAssertEqual(user.id, "user-123")
        XCTAssertEqual(user.email, "test@example.com")
        XCTAssertEqual(user.name, "Test User")
        XCTAssertEqual(user.isAdmin, false)
    }

    func testDecodeTodoList() async throws {
        let json: [String: Any] = [
            "todos": [
                [
                    "id": "todo-1",
                    "userId": "user-1",
                    "title": "Buy milk",
                    "content": NSNull(),
                    "priority": "medium",
                    "completed": false,
                    "dueAt": NSNull(),
                    "createdAt": "2026-01-01T00:00:00.000Z",
                    "updatedAt": "2026-01-01T00:00:00.000Z",
                ],
            ]
        ]

        MockURLProtocol.stubJSON(json)
        tokenStore.accessToken = "fake-token"

        let response: ServerTodoListResponse = try await client.request(.listTodos)
        XCTAssertEqual(response.todos.count, 1)
        XCTAssertEqual(response.todos[0].title, "Buy milk")
        XCTAssertEqual(response.todos[0].priority, .medium)
        XCTAssertFalse(response.todos[0].completed)
    }

    func testDecodeYoungEventDetail() async throws {
        MockURLProtocol.stubJSON([
            "youngId": "young-42",
            "name": "Campus Volunteer Day",
            "category": NSNull(),
            "department": "Student Affairs",
            "organizer": "Volunteer Center",
            "organizerId": "org-1",
            "status": "Open",
            "requiresSignup": true,
            "requiresSignupInfo": true,
            "isOnline": true,
            "onlineMeetingInfo": "800-414-186",
            "externalSponsor": "Partner",
            "allowedAttachmentTypes": ["pdf"],
            "upstreamOrganizerIds": [], "upstreamSponsorIds": [], "tagIds": [], "signupDepartmentIds": [],
            "location": "East Campus",
            "imageUrl": NSNull(),
            "hours": 2.5,
            "capacity": 100,
            "appliedCount": 20,
            "startAt": "2026-09-20T09:00:00+08:00",
            "endAt": "2026-09-20T11:00:00+08:00",
            "applyStartAt": "2026-09-01T00:00:00+08:00",
            "applyEndAt": "2026-09-19T23:59:59+08:00",
            "isActive": true,
            "sourceMissing": false,
            "lastSeenAt": "2026-09-15T00:00:00+08:00",
            "createdAt": NSNull(),
        ])

        let event = try await client.fetchYoungEvent(youngId: "young-42")
        XCTAssertEqual(event.onlineMeetingInfo, "800-414-186")
        XCTAssertEqual(event.allowedAttachmentTypes, ["pdf"])
        XCTAssertEqual(event.requiresSignupInfo, true)
        XCTAssertEqual(event.youngId, "young-42")
        XCTAssertEqual(event.organizerId, "org-1")
        XCTAssertNil(event.organizingUnit)
        XCTAssertNil(event.seriesSessions)
        XCTAssertEqual(event.primaryOrganizerName, "Volunteer Center")
        XCTAssertEqual(event.hours, 2.5)
        XCTAssertTrue(event.isActive)
    }

    func testFetchYoungEventFallsBackForOlderServer() async throws {
        let structuredPath = "/api/catalog/young-events/by-id/young-42"
        let legacyPath = "/api/catalog/young-events/young-42"
        var paths: [String] = []
        MockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            paths.append(url.path)
            let legacy = url.path == legacyPath
            let response = try XCTUnwrap(
                HTTPURLResponse(url: url, statusCode: legacy ? 200 : 404, httpVersion: nil, headerFields: nil)
            )
            let body: [String: Any] = legacy ? [
                "youngId": "young-42", "name": "Campus Volunteer Day", "isActive": true,
                "upstreamOrganizerIds": [], "upstreamSponsorIds": [], "tagIds": [],
                "signupDepartmentIds": [], "allowedAttachmentTypes": [],
                "location": "East Campus", "rawJson": [:],
            ] : ["error": "Not found"]
            return (response, try JSONSerialization.data(withJSONObject: body))
        }

        let event = try await client.fetchYoungEvent(youngId: "young-42")
        XCTAssertEqual(event.location, "East Campus")
        XCTAssertEqual(paths, [structuredPath, legacyPath])
    }

    func testDecodeGuitarSeriesOrganizationRolesAndSessions() async throws {
        let seriesID = "63ab7ffc32913e3cbfedeaeb2b34c10a"
        let chapterID = "2abed35ac3624b5181ff363f1dcfa55d"
        let chapterName = "学生吉他协会高新园区分社"
        let childIDs = [
            "ae8f22a08186a65fca237f044f4162d4",
            "fa69539ec3c42a2de99c827b36e0312f",
            "71a89aa2ed23d50edc35d0ca565d963e",
        ]
        let required: [String: Any] = [
            "upstreamOrganizerIds": [], "upstreamSponsorIds": [], "tagIds": [],
            "signupDepartmentIds": [], "allowedAttachmentTypes": [], "isActive": false,
        ]
        let seriesName = "吉协高新分社 2026 春周常排练"
        let role: [String: Any] = ["sourceId": "211134", "name": "中国科学技术大学"]
        MockURLProtocol.stubJSON(required.merging([
            "youngId": seriesID,
            "name": seriesName,
            "organizer": "中国科学技术大学",
            "organizingUnit": ["sourceId": chapterID, "name": chapterName],
            "sponsors": [role],
            "organizers": [role, ["sourceId": "2100021", "name": NSNull()]],
            "seriesSessions": zip(childIDs, ["周常排练 3.16-3.22", "周常排练 3.30-4.5", "周常排练 4.6-4.13"]).map {
                ["youngId": $0.0, "name": $0.1]
            },
        ]) { _, new in new })

        let series = try await client.fetchYoungEvent(youngId: seriesID)
        XCTAssertEqual(series.primaryOrganizerName, chapterName)
        XCTAssertEqual(series.organizingUnit?.sourceId, chapterID)
        XCTAssertEqual(series.organizingUnit?.organizerId, "school:\(chapterID)")
        XCTAssertEqual(
            ServerYoungOrganizationReference(sourceId: "opaque/id,学院", name: nil).organizerId,
            "school:opaque%2Fid%2C%E5%AD%A6%E9%99%A2"
        )
        XCTAssertEqual(series.sponsors?.first?.sourceId, "211134")
        XCTAssertEqual(series.organizers?.count, 2)
        XCTAssertNil(series.organizers?.last?.name)
        XCTAssertEqual(series.seriesSessions?.map(\.youngId), childIDs)

        MockURLProtocol.stubJSON(required.merging([
            "youngId": childIDs[0],
            "name": "周常排练 3.16-3.22",
            "seriesParent": ["youngId": seriesID, "name": seriesName],
            "seriesSessions": [],
        ]) { _, new in new })
        let session = try await client.fetchYoungEvent(youngId: childIDs[0])
        XCTAssertEqual(session.seriesParent?.youngId, seriesID)
        XCTAssertEqual(session.seriesSessions, [])
    }

    func testFetchYoungEventsFollowsAllPages() async throws {
        var requestedPages: [String] = []
        MockURLProtocol.requestHandler = { request in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            let page = components.queryItems?.first(where: { $0.name == "page" })?.value ?? "1"
            requestedPages.append(page)
            let name = page == "1" ? "First" : "Second"
            let body: [String: Any] = [
                "data": [[
                    "youngId": "young-\(page)",
                    "name": name,
                    "category": NSNull(),
                    "department": NSNull(),
                    "organizer": NSNull(),
                    "organizerId": NSNull(),
                    "status": NSNull(),
                    "requiresSignup": NSNull(),
                    "allowedAttachmentTypes": [], "upstreamOrganizerIds": [], "upstreamSponsorIds": [], "tagIds": [], "signupDepartmentIds": [],
                    "location": NSNull(),
                    "imageUrl": NSNull(),
                    "hours": NSNull(),
                    "capacity": NSNull(),
                    "appliedCount": NSNull(),
                    "startAt": NSNull(),
                    "endAt": NSNull(),
                    "applyStartAt": NSNull(),
                    "applyEndAt": NSNull(),
                    "isActive": false,
                    "sourceMissing": false,
                    "lastSeenAt": NSNull(),
                    "createdAt": NSNull(),
                ]],
                "pagination": ["page": Int(page)!, "pageSize": 1, "total": 2, "totalPages": 2],
                "meta": ["unknownDateCount": 3,
                         "source": ["status": "fresh", "lastSyncedAt": "2026-09-15T00:00:00Z"]],
            ]
            let data = try JSONSerialization.data(withJSONObject: body)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, data)
        }

        let page = try await client.fetchYoungEventsPage()
        XCTAssertEqual(page.data.map(\.youngId), ["young-1", "young-2"])
        XCTAssertEqual(page.unknownDateCount, 3)
        XCTAssertEqual(page.source.status, "fresh")
        XCTAssertEqual(requestedPages, ["1", "2"])
    }

    func testDecodeYoungEventCommentsAndTarget() async throws {
        MockURLProtocol.stubJSON([
            "data": [[
                "id": "comment-1",
                "body": "Looking forward to it",
                "renderedBody": "Looking forward to it",
                "visibility": "public",
                "status": "visible",
                "author": NSNull(),
                "authorHidden": false,
                "isAnonymous": true,
                "isAuthor": false,
                "createdAt": "2026-09-15T00:00:00Z",
                "updatedAt": "2026-09-15T00:00:00Z",
                "parentId": NSNull(),
                "rootId": NSNull(),
                "replies": [],
                "repliesNextCursor": NSNull(),
                "attachments": [],
                "reactions": [[
                    "type": "heart",
                    "count": 2,
                    "viewerHasReacted": true,
                ]],
                "canReact": true,
                "canReply": true,
                "canEdit": false,
                "canDelete": false,
                "canModerate": false,
            ]],
            "pagination": ["page": 1, "pageSize": 100, "total": 1, "totalPages": 1],
            "meta": [
                "hiddenCount": 0,
                "viewer": [
                    "userId": NSNull(), "name": NSNull(), "image": NSNull(),
                    "isAdmin": false, "isAuthenticated": false, "isSuspended": false,
                    "suspensionReason": NSNull(), "suspensionExpiresAt": NSNull(),
                ],
                "target": [
                    "type": "young-event", "targetId": NSNull(),
                    "youngId": "young-42", "youngEventId": NSNull(),
                    "youngEventName": "Campus Volunteer Day",
                ],
            ],
        ])

        let response: ServerCommentListResponse = try await client.request(
            .listComments(
                targetType: "young-event",
                targetId: nil,
                youngId: "young-42",
                sectionId: nil,
                teacherId: nil,
                page: 1,
                pageSize: 100
            )
        )
        XCTAssertEqual(response.comments.count, 1)
        XCTAssertEqual(response.meta.target.youngId, "young-42")
        XCTAssertTrue(response.comments[0].reactions[0].hasReacted)
    }

    // MARK: - Authentication

    func testRequestIncludesAuthHeader() async throws {
        tokenStore.accessToken = "my-jwt-token"
        MockURLProtocol.stubJSON(["id": "u1", "email": "a@b.com", "name": "A", "isAdmin": false])

        let _: ServerUser = try await client.request(.me)

        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 1)
        let authHeader = MockURLProtocol.capturedRequests[0].value(forHTTPHeaderField: "Authorization")
        XCTAssertEqual(authHeader, "Bearer my-jwt-token")
    }

    func testUnauthenticatedRequestOmitsAuthHeader() async throws {
        tokenStore.accessToken = ""
        MockURLProtocol.stubJSON(["campuses": [], "routes": [], "trips": []])

        let _: ServerBusResponse = try await client.request(
            .busSchedule(versionKey: nil)
        )

        let authHeader = MockURLProtocol.capturedRequests[0].value(forHTTPHeaderField: "Authorization")
        XCTAssertNil(authHeader)
    }

    // MARK: - Error Handling

    func testNotFoundThrows() async {
        MockURLProtocol.stubData(Data(), statusCode: 404)
        tokenStore.accessToken = "token"

        do {
            let _: ServerUser = try await client.request(.me)
            XCTFail("Expected ServerError.notFound")
        } catch {
            guard case ServerError.notFound = error else {
                XCTFail("Expected ServerError.notFound, got \(error)")
                return
            }
        }
    }

    func testUnauthorizedWithNoRefreshTokenThrows() async {
        MockURLProtocol.stubData(Data(), statusCode: 401)
        tokenStore.accessToken = "expired"
        tokenStore.refreshToken = ""

        do {
            let _: ServerUser = try await client.request(.me)
            XCTFail("Expected ServerError.notAuthenticated")
        } catch {
            guard case ServerError.notAuthenticated = error else {
                XCTFail("Expected ServerError.notAuthenticated, got \(error)")
                return
            }
        }
    }

    func testBadRequestReturnsMessage() async {
        let errorJSON = try! JSONSerialization.data(
            withJSONObject: ["error": "Invalid input"]
        )
        MockURLProtocol.stubData(errorJSON, statusCode: 400)
        tokenStore.accessToken = "token"

        do {
            let _: ServerUser = try await client.request(.me)
            XCTFail("Expected ServerError.badRequest")
        } catch {
            guard case ServerError.badRequest(let msg) = error else {
                XCTFail("Expected ServerError.badRequest, got \(error)")
                return
            }
            XCTAssertEqual(msg, "Invalid input")
        }
    }

    // MARK: - Token Store

    func testClearTokens() {
        tokenStore.accessToken = "abc"
        tokenStore.refreshToken = "xyz"
        client.clearTokens()
        XCTAssertTrue(tokenStore.accessToken.isEmpty)
        XCTAssertTrue(tokenStore.refreshToken.isEmpty)
    }

    func testIsAuthenticated() {
        tokenStore.accessToken = ""
        XCTAssertFalse(client.isAuthenticated)
        tokenStore.accessToken = "token"
        XCTAssertTrue(client.isAuthenticated)
    }

    // MARK: - Token Refresh

    func testTokenRefreshOn401() async throws {
        var requestCount = 0
        MockURLProtocol.requestHandler = { request in
            requestCount += 1

            if request.url?.path == "/api/account/profile" && requestCount == 1 {
                // First call: 401
                let response = HTTPURLResponse(
                    url: request.url!, statusCode: 401,
                    httpVersion: nil, headerFields: nil
                )!
                return (response, Data())
            } else if request.url?.path.contains("oauth2/token") == true {
                // Token refresh: success
                let tokenJSON = """
                {"access_token":"new-token","token_type":"Bearer","expires_in":3600,"refresh_token":"new-refresh"}
                """.data(using: .utf8)!
                let response = HTTPURLResponse(
                    url: request.url!, statusCode: 200,
                    httpVersion: nil, headerFields: nil
                )!
                return (response, tokenJSON)
            } else {
                // Retry profile: success
                let userJSON = """
                {"id":"u1","email":"a@b.com","name":"A","isAdmin":false}
                """.data(using: .utf8)!
                let response = HTTPURLResponse(
                    url: request.url!, statusCode: 200,
                    httpVersion: nil, headerFields: nil
                )!
                return (response, userJSON)
            }
        }

        tokenStore.accessToken = "expired-token"
        tokenStore.refreshToken = "valid-refresh"

        let user: ServerUser = try await client.request(.me)
        XCTAssertEqual(user.id, "u1")
        XCTAssertEqual(tokenStore.accessToken, "new-token")
        XCTAssertEqual(tokenStore.refreshToken, "new-refresh")
    }

    // MARK: - Date Decoding

    func testTodoListDecodesServerProjectionWithoutOwnerIdentifier() async throws {
        MockURLProtocol.requestHandler = { request in
            let data = Data(#"{"counts":{"total":1,"completed":0,"pending":1},"todos":[{"id":"todo-1","title":"Read chapter 2","content":null,"priority":"medium","completed":false,"dueAt":null,"createdAt":"2026-10-23T08:00:00+08:00","updatedAt":"2026-10-23T08:00:00+08:00"}]}"#.utf8)
            return (HTTPURLResponse(url: request.url!, statusCode: 200,
                                    httpVersion: nil, headerFields: nil)!, data)
        }
        let response = try await client.fetchTodos()
        XCTAssertEqual(response.todos.count, 1)
        XCTAssertEqual(response.todos.first?.title, "Read chapter 2")
        XCTAssertEqual(response.todos.first?.completed, false)
        XCTAssertNil(response.todos.first?.dueAt)
    }

    func testDateDecodingWithFractionalSeconds() throws {
        let json = """
        {"id":"t1","userId":"u1","title":"Test","priority":"low","completed":false,"createdAt":"2026-01-15T10:30:00.123Z","updatedAt":"2026-01-15T10:30:00.123Z"}
        """.data(using: .utf8)!

        let todo = try client.decoder.decode(ServerTodo.self, from: json)
        XCTAssertEqual(todo.id, "t1")

        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents(in: TimeZone(identifier: "UTC")!, from: todo.createdAt)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 1)
        XCTAssertEqual(components.day, 15)
    }

    func testDateDecodingWithoutFractionalSeconds() throws {
        let json = """
        {"id":"t2","userId":"u1","title":"Test2","priority":"high","completed":true,"createdAt":"2026-06-01T08:00:00Z","updatedAt":"2026-06-01T08:00:00Z"}
        """.data(using: .utf8)!

        let todo = try client.decoder.decode(ServerTodo.self, from: json)
        XCTAssertEqual(todo.id, "t2")
        XCTAssertTrue(todo.completed)
    }

    func testYoungCalendarDateUsesShanghaiSundayWeek() {
        var calendar = YoungCalendarDate.calendar
        calendar.timeZone = YoungCalendarDate.shanghai
        let sunday = calendar.date(from: DateComponents(year: 2026, month: 9, day: 20))!
        let weekStart = YoungCalendarDate.weekStart(sunday)
        XCTAssertEqual(YoungCalendarDate.dateString(weekStart), "2026-09-20")

        let range = YoungCalendarDate.range(for: .week, date: sunday)
        XCTAssertEqual(range.from, "2026-09-20")
        XCTAssertEqual(range.to, "2026-09-26")
    }
}
