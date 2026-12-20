import XCTest
@testable import Life_USTC

final class ServerContentRouteTests: XCTestCase {
    private let base = URL(string: "https://life.example")!

    func testSupportedPublicAndWorkspaceDestinationsRoundTrip() {
        let routes: [ServerContentRoute] = [
            .course(1001), .section(42), .teacher(3), .youngEvent("event-1"),
            .organizer("organizer-1"), .comment("comment-1"), .publicProfile("student"),
            .publication("publication-1"), .publicationSources, .todos, .homeworks, .exams, .calendar,
        ]
        for route in routes {
            XCTAssertEqual(ServerContentRoute(url: route.url(baseURL: base), baseURL: base), route)
        }
        XCTAssertEqual(Set(routes).count, routes.count)
        XCTAssertNotEqual(ServerContentRoute.course(42), .section(42))
    }

    func testCustomSchemeUsesTheSameNativeSectionIdentity() {
        let url = URL(string: "dev.tiankaima.life-ustc://catalog/sections/42")!
        XCTAssertEqual(ServerContentRoute(url: url, baseURL: base), .section(42))
    }

    func testOAuthCallbackAndWebsiteOnlyPagesStayOutsideContentRouting() {
        for raw in [
            "dev.tiankaima.life-ustc://auth/callback?code=test-code&state=test-state",
            "https://life.example/account/settings/security",
            "https://life.example/admin", "https://life.example/search?q=course",
            "https://life.example/community/comments/guide",
            "https://life.example/catalog/sections/42/comments",
            "https://life.example/api/catalog/links/resolve?slug=academic",
        ] {
            XCTAssertNil(ServerContentRoute(url: URL(string: raw)!, baseURL: base), raw)
        }
    }

    func testOtherBackendAndInvalidCatalogIdentifiersDoNotOpenCurrentBackendObjects() {
        XCTAssertNil(ServerContentRoute(url: URL(string: "https://another.example/catalog/sections/42")!, baseURL: base))
        XCTAssertNil(ServerContentRoute(url: URL(string: "https://life.example/catalog/sections/0")!, baseURL: base))
        XCTAssertNil(ServerContentRoute(url: URL(string: "https://life.example/catalog/courses/missing")!, baseURL: base))
    }

    func testWebHandoffsPreserveSearchTextAndCanonicalLinkSlug() {
        let search = ServerWebLinks.workspaceSearch("作业 & calendar", baseURL: base)
        XCTAssertEqual(search.path, "/search")
        XCTAssertEqual(URLComponents(url: search, resolvingAgainstBaseURL: false)?.queryItems,
                       [.init(name: "q", value: "作业 & calendar")])
        let link = ServerWebLinks.campusLink("academic", baseURL: base)
        XCTAssertEqual(link.path, "/api/catalog/links/resolve")
        XCTAssertEqual(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
                       [.init(name: "slug", value: "academic")])
    }

    func testPrimaryOwnersRetainPublicPrivateAndPersonalCalendarBoundaries() {
        let groups: [(ServerContentRoute.PrimaryDestination, [ServerContentRoute])] = [
            (.workspace, [.workspace, .todos, .homeworks, .exams, .subscriptions,
                          .activitySubscriptions, .organizerFollows, .notifications]),
            (.calendar, [.calendar]),
            (.campus, [.campus, .catalog, .course(1001), .section(42), .teacher(3),
                       .comment("comment-1"), .publicProfile("student"), .publication("news-1"), .publicationSources]),
            (.activities, [.activities, .activityCalendar, .organizers, .youngEvent("event-1"), .organizer("organizer-1")]),
        ]
        for (owner, routes) in groups {
            for route in routes {
                XCTAssertEqual(route.primaryDestination, owner)
                XCTAssertEqual(ContentViewTab(primaryDestination: owner).rawValue,
                               [ServerContentRoute.PrimaryDestination.workspace: 1, .calendar: 2, .campus: 3, .activities: 4][owner])
            }
        }
    }

    func testNewNativeRootsAndActivityViewsRoundTripWithoutDuplicatePrimarySheets() {
        let routes: [ServerContentRoute] = [.workspace, .campus, .catalog, .activities,
            .activityCalendar, .organizers, .subscriptions, .activitySubscriptions, .organizerFollows, .notifications]
        for route in routes {
            XCTAssertEqual(ServerContentRoute(url: route.url(baseURL: base), baseURL: base), route)
        }
        XCTAssertEqual(Set(routes.map(\.id)).count, routes.count)
        XCTAssertEqual(ServerContentRoute(url: base, baseURL: base), .workspace)
        for route in [ServerContentRoute.workspace, .campus, .activities, .calendar] {
            XCTAssertTrue(route.opensPrimaryRoot)
        }
        for route in [ServerContentRoute.activityCalendar, .subscriptions, .notifications, .course(1001)] {
            XCTAssertFalse(route.opensPrimaryRoot)
        }
    }

    func testNewRootFiltersDatesFragmentsAndUnknownViewsKeepWebsiteFallback() {
        for path in ["/?q=course", "/#section", "/campus?q=course", "/workspace?view=notifications", "/workspace#section", "/catalog?search=course",
                     "/catalog/young-events?active=true", "/catalog/young-events#section", "/catalog/young-events/calendar?month=2026-10",
                     "/catalog/young-events/organizers?search=student", "/workspace/subscriptions?view=notifications",
                     "/workspace/subscriptions/activities?view", "/workspace/subscriptions/activities?view=", "/workspace/subscriptions/activities?view=unknown", "/workspace/subscriptions/activities?view=notifications&unread=true",
                     "/workspace/subscriptions/activities?view=events&view=notifications", "/campus#section"] {
            XCTAssertNil(ServerContentRoute(url: URL(string: "https://life.example" + path)!, baseURL: base), path)
        }
        XCTAssertNil(ServerContentRoute(url: URL(string: "https://foreign.example/campus")!, baseURL: base))
        XCTAssertNil(ServerContentRoute(url: URL(string: "dev.tiankaima.life-ustc://auth/campus")!, baseURL: base))
    }

    func testScopedDirectoriesAndLegacyBookmarksResolveToOneCanonicalAddress() {
        let cases: [(ServerContentRoute, String, [String])] = [
            (.workspace, "/", ["/workspace", "/workspace/overview"]),
            (.subscriptions, "/catalog/sections?list=joined", ["/workspace/subscriptions", "/workspace/subscriptions/sections"]),
            (.activitySubscriptions, "/catalog/young-events?list=tracked", ["/workspace/subscriptions/activities", "/workspace/subscriptions/activities?view=events"]),
            (.organizerFollows, "/catalog/young-organizers?list=following", ["/workspace/subscriptions/activities?manage=organizers", "/workspace/subscriptions/activities?view=organizers"]),
            (.notifications, "/workspace/notifications", ["/workspace/subscriptions/activities?view=notifications"]),
            (.organizers, "/catalog/young-organizers", ["/catalog/young-events/organizers"]),
            (.organizer("school:a+b"), "/catalog/young-organizers/school%3Aa%2Bb", ["/catalog/young-events/organizers/school:a+b"]),
            (.organizer("01%社"), "/catalog/young-organizers/01%25%E7%A4%BE", ["/catalog/young-events/organizers/01%25%E7%A4%BE"]),
        ]
        for (route, canonical, previous) in cases {
            XCTAssertEqual(route.url(baseURL: base).absoluteString, base.absoluteString + canonical)
            for path in [canonical] + previous {
                let url = URL(string: base.absoluteString + path)!
                XCTAssertEqual(ServerContentRoute(url: url, baseURL: base), route, path)
            }
        }
    }

    func testUnsupportedSelectionOrDetailContextRemainsInBrowser() {
        for path in [
            "/search?list=saved&q=A%2BB", "/news?list=saved", "/catalog/young-events?list=saved",
            "/catalog/sections?list=joined&groupBy=teacher", "/catalog/teachers?sections.list=saved",
            "/catalog/young-organizers?list=following&page=2", "/catalog/sections?list=joined&list=joined",
            "/catalog/sections/42#exams", "/workspace/calendar?view=week#today", "/workspace/notifications?unread=true",
            "/catalog/young-organizers/club?search=art", "/news/abc?from=%2Fnews%3Fquery%3Dx",
            "/catalog/young-organizers/org%2Fabc", "/catalog/sections/2147483648",
        ] {
            let link = URL(string: base.absoluteString + path)!
            XCTAssertNil(ServerContentRoute(url: link, baseURL: base), path)
            XCTAssertEqual(ServerContentRoute.websiteURL(for: link, baseURL: base), link)
        }
        let custom = URL(string: "dev.tiankaima.life-ustc://catalog/sections?list=saved&search=%E8%AF%BE#items")!
        XCTAssertEqual(ServerContentRoute.websiteURL(for: custom, baseURL: base)?.absoluteString,
                       "https://life.example/catalog/sections?list=saved&search=%E8%AF%BE#items")
        for raw in ["dev.tiankaima.life-ustc://auth/callback?code=private", "https://another.example/catalog/sections",
                    "https://user@life.example/catalog/sections", "https://life.example/api/workspace/saved-items"] {
            XCTAssertNil(ServerContentRoute.websiteURL(for: URL(string: raw)!, baseURL: base))
        }
    }
}
