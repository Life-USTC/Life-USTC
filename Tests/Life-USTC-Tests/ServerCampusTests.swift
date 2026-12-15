import XCTest
@testable import Life_USTC

final class ServerCampusTests: XCTestCase {
    private var client: ServerClient!

    override func setUp() {
        MockURLProtocol.reset()
        let tokens = MockTokenStore()
        tokens.accessToken = "campus-owner"
        client = ServerClient(configuration: .init(baseURL: URL(string: "https://campus.example")!,
                                                  session: MockURLProtocol.mockSession(), tokenStore: tokens))
    }

    override func tearDown() {
        MockURLProtocol.reset()
        client = nil
    }

    func testPublicCampusEndpointsUseCanonicalLocationsAndCatalogSearchScope() throws {
        let cases: [(ServerEndpoint, String, [String: String])] = [
            (.campusLinks(locale: "en-us"), "/api/catalog/links", ["locale": "en-us"]),
            (.campusWeather(.main), "/api/catalog/weather", ["locationKey": "ustc-main"]),
            (.campusWeather(.gaoxin), "/api/catalog/weather", ["locationKey": "ustc-gaoxin"]),
            (.campusSearch(query: "space & 中国", locale: "zh-cn"), "/api/search",
             ["q": "space & 中国", "scope": "catalog", "limit": "25", "locale": "zh-cn"]),
            (.roomMap(code: "ＧＴ-101"), "/api/catalog/rooms/ＧＴ-101/map", [:]),
        ]
        for (endpoint, path, query) in cases {
            let request = try endpoint.buildURLRequest(baseURL: client.baseURL)
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, path)
            XCTAssertEqual(queryItems(request), query)
        }
    }

    func testBusRoutesAndNextCarryExplicitStopsVersionAndDayWithoutAmbientPreferences() throws {
        let query = ServerBusNextQuery(originCampusId: 2, destinationCampusId: 3, dayType: "sunday", includeDeparted: true,
                                       versionKey: "past-version", atTime: "2035-09-15T10:30:00+08:00", locale: "en-us")
        let next = try ServerEndpoint.busNext(query).buildURLRequest(baseURL: client.baseURL)
        XCTAssertEqual(next.url?.path, "/api/catalog/bus/next")
        XCTAssertEqual(queryItems(next), ["originCampusId": "2", "destinationCampusId": "3", "dayType": "sunday",
                                         "includeDeparted": "true", "limit": "50", "versionKey": "past-version",
                                         "atTime": "2035-09-15T10:30:00+08:00", "locale": "en-us"])
        let routes = try ServerEndpoint.busRoutes(origin: 2, destination: 3, versionKey: nil, locale: "zh-cn")
            .buildURLRequest(baseURL: client.baseURL)
        XCTAssertEqual(queryItems(routes), ["originCampusId": "2", "destinationCampusId": "3", "locale": "zh-cn"])
    }

    func testPreferenceClearEncodesNullAndFalseRatherThanOmittingValues() throws {
        let preference = ServerBusPreference(preferredOriginCampusId: nil, preferredDestinationCampusId: nil, showDepartedTrips: false)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(preference)) as? [String: Any])
        XCTAssertEqual(Set(body.keys), ["preferredOriginCampusId", "preferredDestinationCampusId", "showDepartedTrips"])
        XCTAssertTrue(body["preferredOriginCampusId"] is NSNull)
        XCTAssertTrue(body["preferredDestinationCampusId"] is NSNull)
        XCTAssertEqual(body["showDepartedTrips"] as? Bool, false)
        let request = try ServerEndpoint.setBusPreferences(preference).buildURLRequest(baseURL: client.baseURL)
        XCTAssertEqual(request.url?.path, "/api/workspace/bus-preferences")
        XCTAssertEqual(request.httpMethod, "POST")
    }

    func testPinUsesJsonBatchAndReturnsTheServerEvictionOrder() async throws {
        MockURLProtocol.stubJSON(pins(["b", "c", "d", "new"]))
        let result = try await client.setLinkPinned(slug: "new", pinned: true, expectedRevision: client.sessionRevision)
        let request = try XCTUnwrap(MockURLProtocol.capturedRequests.first)
        XCTAssertEqual(request.url?.path, "/api/workspace/link-pins/batch")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let items = try RequestBody.json(request)["items"] as? [[String: String]]
        XCTAssertEqual(items, [["slug": "new", "action": "pin"]])
        XCTAssertEqual(result.pinnedSlugs, ["b", "c", "d", "new"])
    }

    func testCampusLinkSearchUsesEveryTokenIncludingTonelessPinyin() throws {
        let link = try decode(ServerCampusLink.self, link())
        XCTAssertTrue(link.matches("  JIAOWU   中国  "))
        XCTAssertTrue(link.matches("ACADEMIC example"))
        XCTAssertTrue(link.matches(""))
        XCTAssertFalse(link.matches("jiaowu unmatched"))
    }

    @MainActor
    func testFailedPinReadKeepsPublicLinksUsableAndPreventsWritesUntilRetry() async {
        var unavailable = true
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/links" { return try self.response(request, ["links": [self.link()]]) }
            return try self.response(request, unavailable ? ["error": "Unavailable"] : self.pins(["academic"]), status: unavailable ? 503 : 200)
        }
        let model = ServerCampusLinksModel(client: client)
        await model.load(locale: "en-us")
        XCTAssertEqual(model.links.count, 1)
        XCTAssertFalse(model.canPin)
        XCTAssertNotNil(model.pinError)
        await model.setPinned(slug: "academic", pinned: false)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)
        unavailable = false
        await model.loadPins()
        XCTAssertTrue(model.canPin)
        XCTAssertEqual(model.pinnedSlugs, ["academic"])
    }

    @MainActor
    func testFailedPinWriteRetainsConfirmedPinsAndRetriesExplicitIntent() async {
        var fail = true
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/links" { return try self.response(request, ["links": [self.link()]]) }
            if request.httpMethod == "GET" { return try self.response(request, self.pins(["a", "b", "c", "d"])) }
            return try self.response(request, fail ? ["error": "Unavailable"] : self.pins(["b", "c", "d", "academic"]), status: fail ? 503 : 200)
        }
        let model = ServerCampusLinksModel(client: client)
        await model.load(locale: "en-us")
        await model.setPinned(slug: "academic", pinned: true)
        XCTAssertEqual(model.pinnedSlugs, ["a", "b", "c", "d"])
        XCTAssertTrue(model.canRetryPin)
        fail = false
        await model.retryPin()
        XCTAssertEqual(model.pinnedSlugs, ["b", "c", "d", "academic"])
        XCTAssertNil(model.pinError)
        XCTAssertFalse(model.canRetryPin)
    }

    @MainActor
    func testOldAccountPinsCannotWriteAfterSessionChanges() async {
        MockURLProtocol.requestHandler = { request in
            try self.response(request, request.url?.path == "/api/catalog/links" ? ["links": [self.link()]] : self.pins(["academic"]))
        }
        let model = ServerCampusLinksModel(client: client)
        await model.load(locale: "en-us")
        client.clearTokens()
        client.accessToken = "next-owner"
        XCTAssertTrue(model.pinnedSlugs.isEmpty)
        XCTAssertFalse(model.canPin)
        await model.setPinned(slug: "academic", pinned: false)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)
    }

    func testStopTimeEstimatesMatchServerBoundsAndRounding() throws {
        let trip = try decode(ServerBusTrip.self, trip(times: [600, nil, 631]))
        XCTAssertEqual(ServerBusStopClock.at(campusID: 1, trip: trip), .init(minutes: 600, estimated: false))
        XCTAssertEqual(ServerBusStopClock.at(campusID: 2, trip: trip), .init(minutes: 616, estimated: true))
        for times: [Int?] in [[nil, nil, 631], [600, nil, nil], [1400, nil, 20], [nil, nil, nil]] {
            let unknown = try decode(ServerBusTrip.self, self.trip(times: times))
            XCTAssertNil(ServerBusStopClock.at(campusID: 2, trip: unknown))
        }
    }

    @MainActor
    func testBusTimetableRetryRestoresSavedRouteWithoutWritingPreferences() async throws {
        let suite = "bus-retry-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let recent = try JSONEncoder().encode(ServerRecentBusRoute(origin: 1, destination: 2))
        defaults.set(recent, forKey: ServerBusPlannerModel.recentRouteKey)
        var unavailable = true
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/bus" {
                if unavailable { return try self.response(request, ["error": "Unavailable"], status: 503) }
                return try self.response(request, self.timetable())
            }
            return try self.response(request, ["preference": self.preference(origin: 2, showDeparted: true)])
        }
        let model = ServerBusPlannerModel(client: client, defaults: defaults)

        await model.load()
        XCTAssertNotNil(model.error)
        XCTAssertNil(model.timetable)
        XCTAssertFalse(model.canSavePreference)
        XCTAssertEqual(MockURLProtocol.capturedRequests.map { $0.url?.path }, ["/api/catalog/bus"])

        unavailable = false
        await model.load()
        XCTAssertNil(model.error)
        XCTAssertNil(model.preferenceFailure)
        XCTAssertEqual(model.origin, 2)
        XCTAssertEqual(model.destination, 3)
        XCTAssertTrue(model.showDeparted)
        XCTAssertFalse(model.canSavePreference)
        XCTAssertEqual(defaults.data(forKey: ServerBusPlannerModel.recentRouteKey), recent)
        XCTAssertEqual(MockURLProtocol.capturedRequests.map { $0.url?.path }, [
            "/api/catalog/bus", "/api/catalog/bus", "/api/workspace/bus-preferences",
        ])
        XCTAssertTrue(MockURLProtocol.capturedRequests.allSatisfy { $0.httpMethod == "GET" })
    }

    @MainActor
    func testSelectingStopsBeforeLoadingATimetableDoesNotStartRequests() async {
        let model = ServerBusPlannerModel(client: client)
        model.selectOrigin(1)
        model.selectDestination(2)
        XCTAssertNil(model.departureRequest(locale: "en-us"))
        await model.refreshDepartures(locale: "en-us")
        await model.savePreference()
        XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)
    }

    @MainActor
    func testFailedVersionChangeHidesStaleTripsAndKeepsThePickerAvailableForRetry() async throws {
        var unavailable = true
        let alternate: [String: Any] = [
            "id": 2, "key": "alternate", "title": "Alternate", "importedAt": "2035-09-15T10:30:00+08:00",
        ]
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/bus" {
                var payload = self.timetable()
                payload["availableVersions"] = [alternate]
                if self.queryItems(request)["versionKey"] == "alternate" {
                    if unavailable { return try self.response(request, ["error": "Unavailable"], status: 503) }
                    payload["version"] = alternate
                    payload["trips"] = [self.trip(times: [700, nil, 731])]
                }
                return try self.response(request, payload)
            }
            return try self.response(request, ["preference": self.preference(origin: 2)])
        }
        let model = ServerBusPlannerModel(client: client)
        await model.load()
        model.setShowDeparted(true)
        XCTAssertTrue(model.canSavePreference)
        XCTAssertEqual(model.timetable?.trips.first?.stopTimes.first?.minutesSinceMidnight, 600)
        model.versionKey = "alternate"
        XCTAssertNil(model.timetable)
        XCTAssertNil(model.departureRequest(locale: "en-us"))
        XCTAssertFalse(model.canSavePreference)

        await model.load()
        XCTAssertNotNil(model.error)
        XCTAssertNil(model.timetable)
        XCTAssertEqual(model.availableVersions?.map(\.key), ["alternate"])
        XCTAssertNil(model.departureRequest(locale: "en-us"))
        XCTAssertFalse(model.canSavePreference)
        await model.refreshDepartures(locale: "en-us")
        await model.savePreference()

        unavailable = false
        await model.load()
        XCTAssertNil(model.error)
        XCTAssertEqual(model.timetable?.trips.first?.stopTimes.first?.minutesSinceMidnight, 700)
        XCTAssertEqual(model.departureRequest(locale: "en-us")?.query.versionKey, "alternate")
        XCTAssertTrue(model.showDeparted)
        XCTAssertTrue(model.canSavePreference)
        XCTAssertEqual(MockURLProtocol.capturedRequests.map { $0.url?.path }, [
            "/api/catalog/bus", "/api/workspace/bus-preferences", "/api/catalog/bus", "/api/catalog/bus",
        ])
        XCTAssertTrue(MockURLProtocol.capturedRequests.allSatisfy { $0.httpMethod == "GET" })
    }

    @MainActor
    func testReturningToPreviousTimetableKeepsEditsAndIgnoresItsEarlierDepartureQuery() async throws {
        try await withLoadedBusPlanner { _, model in
            model.selectOrigin(2)
            model.setShowDeparted(true)
            try await startRefresh(model).complete("Current")
            XCTAssertEqual(model.next?.message, "Current")
            XCTAssertNotNil(model.routeResult)

            let previous = await startRefresh(model)
            model.versionKey = "alternate"
            XCTAssertNil(model.timetable)
            XCTAssertNil(model.next)
            XCTAssertNil(model.routeResult)
            model.versionKey = nil
            XCTAssertNotNil(model.timetable)
            XCTAssertEqual(model.origin, 2)
            XCTAssertTrue(model.showDeparted)
            try await previous.complete("Stale")
            XCTAssertNil(model.next)
            XCTAssertNil(model.routeResult)
            try await startRefresh(model).complete("Updated")
            XCTAssertEqual(model.next?.message, "Updated")
        }
    }

    @MainActor
    func testBusPreferenceRetryStopsOnCancellationOrAccountChange() async throws {
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/bus" { return try self.response(request, self.timetable()) }
            return try self.response(request, ["error": "Unavailable"], status: 503)
        }
        let model = ServerBusPlannerModel(client: client)
        await model.load()
        let failure = try XCTUnwrap(model.preferenceFailure)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)

        let retry = Task { @MainActor in await model.retryPreference(failure) }
        retry.cancel()
        await retry.value
        XCTAssertEqual(model.preferenceFailure?.message, failure.message)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)

        let previous = client.sessionRevision
        client.clearTokens()
        client.accessToken = "replacement-owner"
        await model.retryPreference(failure)
        do {
            _ = try await client.fetchBusPreference(expectedRevision: previous)
            XCTFail("A stale preference read must never reach the replacement account")
        } catch is CancellationError {}
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)
        XCTAssertFalse(model.canSavePreference)
    }

    @MainActor
    func testBusSaveRetryOnlyRepeatsTheUnchangedFailedRequest() async throws {
        var unavailable = true
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/bus" { return try self.response(request, self.timetable()) }
            if request.httpMethod == "POST", unavailable {
                return try self.response(request, ["error": "Unavailable"], status: 503)
            }
            if request.httpMethod == "POST" {
                return try self.response(request, ["preference": self.preference(origin: 1, showDeparted: true)])
            }
            return try self.response(request, ["preference": self.preference(origin: 2)])
        }
        let model = ServerBusPlannerModel(client: client)
        await model.load()
        model.setShowDeparted(true)
        await model.savePreference()
        let old = try XCTUnwrap(model.preferenceFailure)

        model.selectOrigin(1)
        XCTAssertNil(model.preferenceFailure)
        await model.retryPreference(old)
        XCTAssertTrue(model.canSavePreference)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 3)

        await model.savePreference()
        let current = try XCTUnwrap(model.preferenceFailure)
        unavailable = false
        await model.retryPreference(old)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 4)
        await model.retryPreference(current)
        await model.retryPreference(current)
        XCTAssertNil(model.preferenceFailure)
        XCTAssertFalse(model.canSavePreference)
        let requests = MockURLProtocol.capturedRequests
        XCTAssertEqual(requests.map(\.httpMethod), ["GET", "GET", "POST", "POST", "POST"])
        let writes = try requests.filter { $0.httpMethod == "POST" }.map { try RequestBody.json($0) as NSDictionary }
        XCTAssertEqual(writes.first?["preferredOriginCampusId"] as? Int, 2)
        XCTAssertEqual(writes.last?["preferredOriginCampusId"] as? Int, 1)
        XCTAssertEqual(writes.dropFirst().first, writes.last)
    }

    @MainActor
    func testBusSaveMismatchChecksStoredStopsBeforeAnotherWrite() async throws {
        var reply = preference(origin: 2)
        var unavailable = false
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/bus" { return try self.response(request, self.timetable()) }
            if unavailable { return try self.response(request, ["error": "Unavailable"], status: 503) }
            return try self.response(request, ["preference": reply])
        }
        let model = ServerBusPlannerModel(client: client)
        await model.load()
        model.selectOrigin(1)
        model.setShowDeparted(true)
        await model.savePreference()
        let check = try XCTUnwrap(model.preferenceFailure)
        XCTAssertFalse(model.canSavePreference)
        await model.savePreference()
        unavailable = true
        await model.retryPreference(check)
        let read = try XCTUnwrap(model.preferenceFailure)
        XCTAssertFalse(model.canSavePreference)

        unavailable = false
        await model.retryPreference(read)
        XCTAssertNil(model.preferenceFailure)
        XCTAssertTrue(model.canSavePreference)
        XCTAssertEqual(model.origin, 1)
        XCTAssertEqual(model.destination, 3)
        XCTAssertTrue(model.showDeparted)
        XCTAssertEqual(MockURLProtocol.capturedRequests.map(\.httpMethod), ["GET", "GET", "POST", "GET", "GET"])

        reply = preference(origin: 1, showDeparted: true)
        await model.savePreference()
        XCTAssertNil(model.preferenceFailure)
        XCTAssertFalse(model.canSavePreference)
        let writes = MockURLProtocol.capturedRequests.filter { $0.httpMethod == "POST" }
        XCTAssertEqual(writes.count, 2)
        for request in writes { XCTAssertEqual(try RequestBody.json(request) as NSDictionary, reply as NSDictionary) }
    }

    @MainActor
    func testBusSaveMissingStopRequiresAReadEvenWhenClearingBothStops() async throws {
        for key in ["preferredOriginCampusId", "preferredDestinationCampusId"] {
            MockURLProtocol.reset()
            var reply = preference(origin: 2)
            MockURLProtocol.requestHandler = { request in
                if request.url?.path == "/api/catalog/bus" { return try self.response(request, self.timetable()) }
                return try self.response(request, ["preference": reply])
            }
            let model = ServerBusPlannerModel(client: client)
            await model.load()
            model.selectOrigin(nil)
            model.selectDestination(nil)
            reply = ["preferredOriginCampusId": NSNull(), "preferredDestinationCampusId": NSNull(),
                     "showDepartedTrips": false]
            reply.removeValue(forKey: key)
            await model.savePreference()
            let check = try XCTUnwrap(model.preferenceFailure)
            XCTAssertFalse(model.canSavePreference)
            reply[key] = NSNull()
            await model.retryPreference(check)
            await model.retryPreference(check)
            XCTAssertNil(model.preferenceFailure)
            XCTAssertNil(model.origin)
            XCTAssertNil(model.destination)
            XCTAssertFalse(model.canSavePreference)
            let requests = MockURLProtocol.capturedRequests
            XCTAssertEqual(requests.map(\.httpMethod), ["GET", "GET", "POST", "GET"])
            let write = try XCTUnwrap(requests.first { $0.httpMethod == "POST" })
            XCTAssertEqual(try RequestBody.json(write) as NSDictionary, reply as NSDictionary)
        }
    }

    @MainActor
    func testBusConfirmationCannotClearNewEditsWhenTheReadFinishes() async throws {
        try await withPendingBusConfirmation { _, model, read in
            model.selectOrigin(1)
            let pending = try XCTUnwrap(DeferredBusURLProtocol.requests.last)
            try pending.complete(["preference": self.preference(origin: 2, showDeparted: true)])
            await read.value
            XCTAssertEqual(model.origin, 1)
            XCTAssertTrue(model.showDeparted)
            XCTAssertTrue(model.canSavePreference)
        }
    }

    @MainActor
    func testCancelledBusConfirmationCanOnlyBeRetriedByTheSameAccount() async throws {
        for switchAccount in [false, true] {
            try await withPendingBusConfirmation { client, model, read in
                if switchAccount {
                    client.clearTokens()
                    client.accessToken = "next-bus-owner"
                }
                read.cancel()
                await read.value
                XCTAssertFalse(model.canSavePreference)
                if switchAccount {
                    XCTAssertNil(model.preferenceFailure)
                } else {
                    let retry = try XCTUnwrap(model.preferenceFailure)
                    self.serveStoredBusPreference(showDeparted: true)
                    await model.retryPreference(retry)
                    XCTAssertNil(model.preferenceFailure)
                    XCTAssertFalse(model.canSavePreference)
                    XCTAssertEqual(DeferredBusURLProtocol.requests.count, 5)
                    XCTAssertEqual(DeferredBusURLProtocol.requests.last?.request.httpMethod, "GET")
                }
            }
        }
    }

    @MainActor
    private func serveStoredBusPreference(showDeparted: Bool) {
        DeferredBusURLProtocol.onRequest = {
            guard let pending = DeferredBusURLProtocol.requests.last else { return }
            do {
                let route = pending.request.url?.path == "/api/catalog/bus"
                let preference = self.preference(origin: 2, showDeparted: showDeparted)
                try pending.complete(route ? self.timetable() : ["preference": preference])
            } catch {
                pending.client?.urlProtocol(pending, didFailWithError: error)
            }
        }
    }

    @MainActor
    private func withPendingBusConfirmation(
        _ exercise: @MainActor (ServerClient, ServerBusPlannerModel, Task<Void, Never>) async throws -> Void
    ) async throws {
        try await withDeferredBusClient { client in
            client.accessToken = "bus-owner"
            let model = ServerBusPlannerModel(client: client)
            self.serveStoredBusPreference(showDeparted: false)
            await model.load()
            model.setShowDeparted(true)
            await model.savePreference()
            let check = try XCTUnwrap(model.preferenceFailure)
            let waiting = expectation(description: "Checking stored stops")
            DeferredBusURLProtocol.onRequest = { waiting.fulfill() }
            let read = Task { await model.retryPreference(check) }
            defer { read.cancel() }
            await fulfillment(of: [waiting], timeout: 2)
            XCTAssertEqual(DeferredBusURLProtocol.requests.map(\.request.httpMethod), ["GET", "GET", "POST", "GET"])
            try await exercise(client, model, read)
        }
    }

    @MainActor
    func testOlderRefreshCannotEndTheNextLoadOfTheSameTimetable() async throws {
        try await withDeferredBusClient { client in
            let model = ServerBusPlannerModel(client: client)
            let first = expectation(description: "First timetable read started")
            DeferredBusURLProtocol.onRequest = { first.fulfill() }
            let previous = Task { await model.load() }
            defer { previous.cancel() }
            await fulfillment(of: [first], timeout: 2)
            let second = expectation(description: "Second timetable read started")
            DeferredBusURLProtocol.onRequest = { second.fulfill() }
            let current = Task { await model.load() }
            defer { current.cancel() }
            await fulfillment(of: [second], timeout: 2)
            let requests = DeferredBusURLProtocol.requests
            guard requests.count == 2 else { return XCTFail("Expected two timetable reads") }

            try requests[0].complete(["error": "Offline"], status: 503)
            await previous.value
            XCTAssertTrue(model.isLoading)
            XCTAssertNil(model.error)
            try requests[1].complete(timetable())
            await current.value
            XCTAssertFalse(model.isLoading)
            XCTAssertNotNil(model.timetable)
            XCTAssertNil(model.error)
        }
    }

    @MainActor
    func testLateTimetableCannotReplaceTheSelectedVersionOrRestoreAnOldError() async throws {
        try await checkReplacedBusLoad(holding: "/api/catalog/bus")
    }

    @MainActor
    func testLatePreferenceReadCannotReplaceTheSavedStopsOrRestoreAnOldError() async throws {
        try await checkReplacedBusLoad(holding: "/api/workspace/bus-preferences")
    }

    @MainActor
    private func checkReplacedBusLoad(holding path: String) async throws {
        let timetablePath = "/api/catalog/bus"
        let preferencePath = "/api/workspace/bus-preferences"
        for status in [200, 503] {
            try await withDeferredBusClient { client in
                client.accessToken = "bus-owner"
                let model = ServerBusPlannerModel(client: client)
                let started = expectation(description: "First \(path) started")
                var held: DeferredBusURLProtocol?
                DeferredBusURLProtocol.onRequest = {
                    guard let request = DeferredBusURLProtocol.requests.last else { return }
                    if held == nil && request.request.url?.path == path {
                        held = request
                        started.fulfill()
                        return
                    }
                    do {
                        if request.request.url?.path == timetablePath {
                            var payload = self.timetable()
                            if self.queryItems(request.request)["versionKey"] == "alternate" {
                                payload["version"] = ["id": 2, "key": "alternate", "title": "Alternate",
                                                      "importedAt": "2035-09-15T10:30:00+08:00"]
                            }
                            try request.complete(payload)
                        } else {
                            try request.complete(["preference": self.preference(origin: 2, showDeparted: true)])
                        }
                    } catch {
                        request.client?.urlProtocol(request, didFailWithError: error)
                    }
                }
                let previous = Task { await model.load() }
                defer { previous.cancel() }
                await fulfillment(of: [started], timeout: 2)
                let pending = try XCTUnwrap(held)
                model.versionKey = "alternate"
                await model.load()
                XCTAssertEqual(model.timetable?.version?.key, "alternate")
                XCTAssertEqual(model.origin, 2)

                let stale = path == timetablePath ? timetable() : ["preference": preference(origin: 1)]
                try pending.complete(stale, status: status)
                await previous.value
                XCTAssertEqual(model.timetable?.version?.key, "alternate")
                XCTAssertEqual(model.origin, 2)
                XCTAssertTrue(model.showDeparted)
                XCTAssertNil(model.error)
                XCTAssertNil(model.preferenceFailure)
                XCTAssertFalse(model.isLoading)
                let requests = DeferredBusURLProtocol.requests.map(\.request)
                let initial = path == timetablePath ? [timetablePath] : [timetablePath, preferencePath]
                XCTAssertEqual(requests.compactMap(\.url?.path), initial + [timetablePath, preferencePath])
                XCTAssertTrue(requests.allSatisfy { $0.httpMethod == "GET" })
            }
        }
    }

    @MainActor
    func testLateBusSaveLeavesNewEditsAndReplacementAccountsAlone() async throws {
        try await withDeferredBusClient { client in
            client.accessToken = "bus-owner"
            let model = ServerBusPlannerModel(client: client)
            var beforeReply: () -> Void = {}
            var offline = false
            DeferredBusURLProtocol.onRequest = {
                guard let pending = DeferredBusURLProtocol.requests.last else { return }
                if pending.request.httpMethod == "POST" {
                    XCTAssertTrue(model.isSavingPreference)
                    beforeReply()
                }
                do {
                    if offline { throw URLError(.notConnectedToInternet) }
                    let route = pending.request.url?.path == "/api/catalog/bus"
                    try pending.complete(route ? self.timetable() : ["preference": self.preference(origin: 2)])
                } catch {
                    pending.client?.urlProtocol(pending, didFailWithError: error)
                }
            }
            await model.load()
            model.setShowDeparted(true)
            beforeReply = { model.selectOrigin(1) }
            await model.savePreference()
            XCTAssertTrue(model.canSavePreference)
            XCTAssertNil(model.preferenceFailure)

            offline = true
            beforeReply = { model.setShowDeparted(false) }
            await model.savePreference()
            XCTAssertTrue(model.canSavePreference)
            XCTAssertNil(model.preferenceFailure)

            beforeReply = {
                client.clearTokens()
                client.accessToken = "next-bus-owner"
            }
            await model.savePreference()
            XCTAssertNil(model.preferenceFailure)
            XCTAssertFalse(model.canSavePreference)
            XCTAssertEqual(DeferredBusURLProtocol.requests.map(\.request.httpMethod), ["GET", "GET", "POST", "POST", "POST"])
        }
    }

    @MainActor
    func testBusPreferenceReadFailureNeverWritesDefaultsAndRetryKeepsAnExplicitSelection() async throws {
        var fail = true
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/bus" { return try self.response(request, self.timetable()) }
            return try self.response(request, fail ? ["error": "Unavailable"] : ["preference": self.preference(origin: 2)], status: fail ? 503 : 200)
        }
        let model = ServerBusPlannerModel(client: client)
        await model.load()
        model.selectOrigin(1)
        XCTAssertFalse(model.canSavePreference)
        await model.savePreference()
        XCTAssertFalse(MockURLProtocol.capturedRequests.contains { $0.httpMethod == "POST" })
        fail = false
        let failure = try XCTUnwrap(model.preferenceFailure)
        await model.retryPreference(failure)
        await model.retryPreference(failure)
        XCTAssertNil(model.preferenceFailure)
        XCTAssertEqual(MockURLProtocol.capturedRequests.map(\.httpMethod), ["GET", "GET", "GET"])
        XCTAssertEqual(model.origin, 1, "Resolving saved preferences must not overwrite the in-progress explicit route choice")
        XCTAssertTrue(model.canSavePreference)
    }

    @MainActor
    func testBusSavedPreferenceSuppliesExplicitStopsAndWritesOnlyWhenRequested() async throws {
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/bus" { return try self.response(request, self.timetable()) }
            if request.httpMethod == "POST" {
                XCTAssertEqual(try RequestBody.json(request)["showDepartedTrips"] as? Bool, false)
                return try self.response(request, ["preference": self.preference(origin: 2, showDeparted: false)])
            }
            return try self.response(request, ["preference": self.preference(origin: 2, showDeparted: true)])
        }
        let model = ServerBusPlannerModel(client: client)
        await model.load()
        XCTAssertEqual(model.origin, 2)
        XCTAssertEqual(model.destination, 3)
        XCTAssertTrue(model.showDeparted)
        XCTAssertFalse(model.canSavePreference)
        XCTAssertEqual(MockURLProtocol.capturedRequests.count, 2)
        model.setShowDeparted(false)
        await model.savePreference()
        XCTAssertFalse(model.canSavePreference)
        XCTAssertEqual(MockURLProtocol.capturedRequests.last?.httpMethod, "POST")
    }

    @MainActor
    func testInvalidBusSelectionClearsLoadingBeforePreviousRequestsFinish() async throws {
        let invalidDestinations: [Int?] = [1, nil]
        for destination in invalidDestinations {
            try await withLoadedBusPlanner { _, model in
                model.selectOrigin(1)
                model.selectDestination(2)
                let previous = await startRefresh(model)
                XCTAssertTrue(model.isLoadingDepartures)

                model.selectDestination(destination)
                await model.refreshDepartures(locale: "en-us")
                XCTAssertFalse(model.isLoadingDepartures, "Invalid selection must stop loading immediately")
                XCTAssertEqual(DeferredBusURLProtocol.requests.count, 2)
                XCTAssertNil(model.next)
                XCTAssertNil(model.routeResult)

                try await previous.complete("Old")
                XCTAssertFalse(model.isLoadingDepartures, "The previous query must not leave loading active")
                XCTAssertNil(model.next)
                XCTAssertNil(model.routeResult)
            }
        }
    }

    @MainActor
    func testBusRefreshKeepsRowsUntilReplacementAndIgnoresOlderSameRouteResponse() async throws {
        try await withLoadedBusPlanner { _, model in
            model.selectOrigin(1)
            model.selectDestination(2)
            try await startRefresh(model).complete("Initial")
            let earlier = await startRefresh(model)
            XCTAssertEqual(model.next?.message, "Initial")
            XCTAssertNotNil(model.routeResult)
            XCTAssertFalse(model.isLoadingDepartures)

            try await startRefresh(model).complete("Latest")
            try await earlier.complete("Outdated")
            XCTAssertEqual(model.next?.message, "Latest")
            try await startRefresh(model).complete("Offline", status: 503)
            XCTAssertNil(model.next)
            XCTAssertNotNil(model.departureError)
            XCTAssertFalse(model.isLoadingDepartures)
        }
    }

    @MainActor
    func testChangingRouteLocaleOrSessionClearsPreviouslyDisplayedBusTimes() async throws {
        try await withLoadedBusPlanner { client, model in
            model.selectOrigin(1)
            model.selectDestination(2)
            try await startRefresh(model).complete("Original")
            model.reverse()
            let reverse = await startRefresh(model)
            XCTAssertNil(model.next)
            XCTAssertNil(model.routeResult)
            try await reverse.complete("Reversed")
            XCTAssertEqual(model.next?.message, "Reversed")

            let localized = await startRefresh(model, locale: "zh-cn")
            XCTAssertNil(model.next)
            try await localized.complete("新班次")
            XCTAssertEqual(model.next?.message, "新班次")
            client.clearTokens()
            let signedOut = await startRefresh(model, locale: "zh-cn")
            XCTAssertNil(model.next)
            try await signedOut.complete("Signed out")
            XCTAssertEqual(model.next?.message, "Signed out")
        }
    }

    @MainActor
    private func withLoadedBusPlanner(
        _ run: @MainActor (ServerClient, ServerBusPlannerModel) async throws -> Void
    ) async throws {
        try await withDeferredBusClient { client in
            let suite = "bus-versions-\(UUID())"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            let model = ServerBusPlannerModel(client: client, defaults: defaults)
            DeferredBusURLProtocol.onRequest = {
                guard let request = DeferredBusURLProtocol.requests.last else { return }
                do { try request.complete(self.timetable()) }
                catch { request.client?.urlProtocol(request, didFailWithError: error) }
            }
            await model.load()
            DeferredBusURLProtocol.onRequest = nil
            XCTAssertNotNil(model.timetable)
            try await run(client, model)
        }
    }

    @MainActor
    private func withDeferredBusClient(_ run: @MainActor (ServerClient) async throws -> Void) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DeferredBusURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = ServerClient(configuration: .init(baseURL: URL(string: "https://campus.example")!,
                                                      session: session, tokenStore: MockTokenStore()))
        defer {
            session.invalidateAndCancel()
            DeferredBusURLProtocol.requests = []
            DeferredBusURLProtocol.onRequest = nil
        }
        try await run(client)
    }

    @MainActor
    private func startRefresh(_ model: ServerBusPlannerModel, locale: String = "en-us") async -> PendingBusRefresh {
        DeferredBusURLProtocol.requests = []
        let started = expectation(description: "Both departure requests started")
        started.expectedFulfillmentCount = 2
        DeferredBusURLProtocol.onRequest = { started.fulfill() }
        let task = Task { await model.refreshDepartures(locale: locale) }
        await fulfillment(of: [started], timeout: 2)
        DeferredBusURLProtocol.onRequest = nil
        if DeferredBusURLProtocol.requests.count != 2 { task.cancel() }
        return PendingBusRefresh(task: task, requests: DeferredBusURLProtocol.requests)
    }

    func testWeatherRetainsAbsentObservationAndUnknownTemperature() throws {
        let snapshot: [String: Any] = ["location": ["key": "ustc-main", "name": "Main", "adcode": "340100"],
            "fetchedAt": "2035-09-15T10:30:00+08:00", "providers": ["open-meteo"],
            "current": ["source": "open-meteo", "temperature": NSNull(), "condition": ["text": "Unavailable", "icon": "unknown"]],
            "hourly": [], "daily": [], "alerts": [], "extensions": [:]]
        let value = try decode(ServerWeatherSnapshot.self, snapshot)
        XCTAssertNil(value.current.temperature)
        XCTAssertNil(value.current.observedAt)
        XCTAssertEqual(value.current.source, "open-meteo")
        XCTAssertTrue(value.hourly.isEmpty)
    }

    func testRoomOverviewDoesNotClaimAHighlightedRoom() throws {
        let overview = try decode(ServerRoomMap.self, ["code": "GT-101", "building": NSNull(), "floor": NSNull(),
            "status": "overview", "imageUrl": "https://static.example/floor.png", "sourceImageUrl": "https://static.example/floor.png"])
        XCTAssertEqual(overview.status, .overview)
        XCTAssertNil(overview.building)
        XCTAssertNil(overview.floor)
    }

    @MainActor
    func testFailedPinRefreshKeepsConfirmedPinsButRequiresReadRetryBeforeWriting() async {
        var fail = false
        MockURLProtocol.requestHandler = { request in
            if request.url?.path == "/api/catalog/links" { return try self.response(request, ["links": [self.link()]]) }
            return try self.response(request, fail ? ["error": "Unavailable"] : self.pins(["academic"]), status: fail ? 503 : 200)
        }
        let model = ServerCampusLinksModel(client: client)
        await model.load(locale: "en-us")
        XCTAssertTrue(model.canPin)
        fail = true
        await model.loadPins()
        XCTAssertEqual(model.pinnedSlugs, ["academic"])
        XCTAssertFalse(model.canPin)
        await model.setPinned(slug: "academic", pinned: false)
        XCTAssertFalse(MockURLProtocol.capturedRequests.contains { $0.httpMethod == "POST" })
    }

    @MainActor
    func testCompleteTimetableDoesNotUseNextDepartureResultLimit() async {
        var full = timetable()
        full["trips"] = (0..<75).map { index in
            var value = trip(times: [600 + index, nil, 630 + index])
            value["id"] = index + 1
            value["position"] = index
            return value
        }
        MockURLProtocol.requestHandler = { request in
            try self.response(request, request.url?.path == "/api/catalog/bus" ? full : ["preference": self.preference(origin: 1)])
        }
        let model = ServerBusPlannerModel(client: client)
        await model.load()
        model.dayType = "weekday"
        model.setShowDeparted(true)
        XCTAssertEqual(model.trips(for: 1).count, 75)
        XCTAssertEqual(model.trips(for: 1).last?.id, 75)
    }

    @MainActor
    func testRoomCodeUsesServerNormalizationAndRejectsInvalidInputWithoutRequest() async {
        XCTAssertEqual(ServerRoomMapModel.normalizedCode("  ｇｔ-１０１  "), "GT-101")
        XCTAssertEqual(ServerRoomMapModel.normalizedCode("3a204"), "3A204")
        for invalid in ["", "../3A204", "A--1", "-A1", "A1-", String(repeating: "a", count: 65)] {
            XCTAssertNil(ServerRoomMapModel.normalizedCode(invalid))
        }
        let model = ServerRoomMapModel(client: client)
        await model.lookup("../3A204")
        XCTAssertNotNil(model.error)
        XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)
    }

    @MainActor
    func testRoomLookupRetriesTransportFailureAndRetainsServerOverviewStatus() async {
        let model = ServerRoomMapModel(client: client)
        MockURLProtocol.stubJSON(["error": "Unavailable"], statusCode: 503)
        await model.lookup("3a204")
        XCTAssertNotNil(model.error)
        XCTAssertNil(model.result)
        MockURLProtocol.stubJSON(["code": "3A204", "status": "overview", "imageUrl": "/map.png"])
        await model.lookup("3a204")
        XCTAssertEqual(model.result?.code, "3A204")
        XCTAssertEqual(model.result?.status, .overview)
        XCTAssertEqual(MockURLProtocol.capturedRequests.last?.url?.path, "/api/catalog/rooms/3A204/map")
        XCTAssertNil(model.error)
    }

    @MainActor
    func testSearchHonorsQueryBoundsAndUsesPublicCatalogScope() async throws {
        let model = ServerCampusSearchModel(client: client)
        for invalid in [" a ", "", String(repeating: "x", count: 201)] {
            await model.search(invalid, locale: "en-us")
        }
        XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)
        MockURLProtocol.stubJSON(["query": "Computer Science", "groups": []])
        await model.search("  Computer Science  ", locale: "en-us")
        let request = try XCTUnwrap(MockURLProtocol.capturedRequests.last)
        XCTAssertEqual(queryItems(request)["q"], "Computer Science")
        XCTAssertEqual(queryItems(request)["scope"], "catalog")
        XCTAssertEqual(model.result?.query, "Computer Science")
        await model.search("x", locale: "en-us")
        XCTAssertNil(model.result)
        XCTAssertFalse(model.isLoading)
    }

    func testSearchUsesNativeCourseSectionAndTeacherIdentifiers() throws {
        let cases: [(String, String, ServerCampusSearchDestination)] = [
            ("courses", "course:123", .course(123)), ("sections", "section:456", .section(456)),
            ("teachers", "teacher:789", .teacher(789)),
            ("links", "link:academic", .external(URL(string: "https://academic.example")!)),
        ]
        for (group, id, expected) in cases {
            let item = try decode(ServerGlobalSearchResponse.Item.self,
                                  ["id": id, "title": "Result", "href": "https://academic.example"])
            XCTAssertEqual(ServerCampusSearchDestination(item: item, group: group), expected)
        }
    }

    private func pins(_ slugs: [String]) -> [String: Any] { ["pinnedSlugs": slugs, "maxPinnedLinks": 4, "error": NSNull()] }
    private func link() -> [String: Any] {
        ["slug": "academic", "title": "中国 Academic", "url": "https://academic.example", "description": "教务", "titlePinyin": "zhongguo",
         "descriptionPinyin": "jiaowu", "category": "academic", "icon": "book-open", "group": "study", "locale": "en-us"]
    }
    private func campus(_ id: Int) -> [String: Any] {
        ["id": id, "nameCn": "Campus \(id)", "nameEn": "Campus \(id)", "latitude": 31.8, "longitude": 117.2]
    }
    private func trip(times: [Int?]) -> [String: Any] {
        ["id": 1, "routeId": 1, "dayType": "weekday", "position": 0,
         "stopTimes": times.enumerated().map { index, minutes in
             ["stopOrder": index, "campusId": index + 1, "minutesSinceMidnight": minutes as Any? ?? NSNull()] as [String: Any]
         }]
    }
    private func timetable() -> [String: Any] {
        ["locale": "en-us", "fetchedAt": "2035-09-15T10:30:00+08:00", "version": NSNull(), "availableVersions": [],
         "campuses": [campus(1), campus(2), campus(3)], "routes": [["id": 1, "nameCn": "Route", "stops": (1...3).map { ["stopOrder": $0, "campus": campus($0)] }]],
         "trips": [trip(times: [600, nil, 631])], "notice": NSNull()]
    }
    private func preference(origin: Int, showDeparted: Bool = false) -> [String: Any] {
        ["preferredOriginCampusId": origin, "preferredDestinationCampusId": 3, "showDepartedTrips": showDeparted]
    }
    private func decode<T: Decodable>(_ type: T.Type, _ object: [String: Any]) throws -> T {
        try client.decoder.decode(type, from: JSONSerialization.data(withJSONObject: object))
    }
    private func queryItems(_ request: URLRequest) -> [String: String] {
        Dictionary(uniqueKeysWithValues: (URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }
    private func response(_ request: URLRequest, _ object: [String: Any], status: Int = 200) throws -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
         try JSONSerialization.data(withJSONObject: object))
    }
}

@MainActor
private struct PendingBusRefresh {
    let task: Task<Void, Never>
    let requests: [DeferredBusURLProtocol]

    func complete(_ message: String, status: Int = 200) async throws {
        defer { task.cancel() }
        for request in requests {
            if request.request.url?.path == "/api/catalog/bus/routes" {
                try request.complete(["total": 0, "routes": []])
            } else {
                try request.complete(["atTime": "2035-09-15T10:30:00+08:00", "dayType": "weekday", "totalRoutes": 0,
                                      "departures": [], "message": message], status: status)
            }
        }
        await task.value
    }
}

private final class DeferredBusURLProtocol: URLProtocol {
    @MainActor static var requests: [DeferredBusURLProtocol] = []
    @MainActor static var onRequest: (() -> Void)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Task { @MainActor in
            Self.requests.append(self)
            Self.onRequest?()
        }
    }

    override func stopLoading() {}

    @MainActor
    func complete(_ json: [String: Any], status: Int = 200) throws {
        let response = HTTPURLResponse(url: request.url!, statusCode: status,
                                       httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try JSONSerialization.data(withJSONObject: json))
        client?.urlProtocolDidFinishLoading(self)
    }
}
