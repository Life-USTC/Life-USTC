import SwiftData
import XCTest
@testable import Life_USTC

final class FeedReaderTests: XCTestCase {
    private let catalogURL = URL(string: "https://example.test/sources")!
    private let cutoff = Date(timeIntervalSince1970: 1_800_000_000)

    func testPreviousPreferencesRoundTripWithoutLosingUnknownSources() throws {
        XCTAssertEqual(FeedSelection.key, "feedSourceNameListToRemove")
        var selection = try XCTUnwrap(FeedSelection(rawValue: #"["教务处","News","教务处"]"#))
        XCTAssertFalse(selection.shows("教务处"))
        selection.setVisible(true, name: "教务处")
        selection.setVisible(false, name: "Library")
        XCTAssertTrue(selection.shows("教务处"))
        XCTAssertEqual(try XCTUnwrap([String](rawValue: selection.rawValue)).sorted(), ["Library", "News"])
        XCTAssertEqual(FeedSelection(rawValue: selection.rawValue), selection)
    }

    func testHidingSelectionFiltersCachedArticlesAndSearchWithoutDeletingThem() {
        let news = source("News", titles: ["First", "Campus news"])
        let second = source("News", titles: ["Other news"], path: "second")
        let library = source("Library", titles: ["Campus workshop", "Library hours"])
        var selection = FeedSelection()
        func reader(_ search: String = "") -> FeedReader {
            FeedReader(sources: [news, second, library], selection: selection, selectedURL: news.url, search: search)
        }

        XCTAssertEqual(reader().articles.map(\.title), ["Campus news", "First"])
        selection.setVisible(false, name: "News")
        XCTAssertNil(reader().selected)
        XCTAssertEqual(reader().sources.map(\.name), ["Library"])
        XCTAssertEqual(reader("  LIBRARY\tCampus ").articles.map(\.title), ["Campus workshop"])
        XCTAssertTrue(reader("news").articles.isEmpty)
        selection.setVisible(false, name: "Library")
        XCTAssertTrue(reader().sources.isEmpty)
        XCTAssertTrue(reader().articles.isEmpty)
        selection.setVisible(true, name: "News")
        XCTAssertEqual(reader().articles.map(\.title), ["Campus news", "First"])
        XCTAssertEqual(second.feeds.map(\.title), ["Other news"])
    }

    func testOpeningOneArticleAndMarkingResultsPreserveOtherUnreadArticles() {
        let source = source("News", titles: ["Today", "Tomorrow", "Other"])
        let hidden = self.source("Hidden", titles: ["Today"])
        let other = self.source("Other", titles: ["Today"])
        let state = FeedReadState(urls: ["https://example.test/old"], cutoff: cutoff)
        XCTAssertFalse(state.isRead(source.feeds[0]))
        let opened = FeedReadState(urls: state.markingRead([source.feeds[1]]), cutoff: cutoff)
        XCTAssertTrue(opened.isRead(source.feeds[1]))
        XCTAssertFalse(opened.isRead(source.feeds[0]))
        XCTAssertFalse(opened.isRead(source.feeds[2]))

        var selection = FeedSelection()
        selection.setVisible(false, name: "Hidden")
        let reader = FeedReader(sources: [source, hidden, other], selection: selection,
                                selectedURL: source.url, search: "today")
        let marked = opened.markingRead(reader.articles)
        XCTAssertTrue(marked.contains("https://example.test/old"))
        let after = FeedReadState(urls: marked, cutoff: cutoff)
        XCTAssertTrue(after.isRead(source.feeds[0]))
        XCTAssertTrue(after.isRead(source.feeds[1]))
        XCTAssertFalse(after.isRead(source.feeds[2]))
        XCTAssertFalse(after.isRead(hidden.feeds[0]))
        XCTAssertFalse(after.isRead(other.feeds[0]))
        source.feeds[2].datePosted = cutoff.addingTimeInterval(-1)
        XCTAssertTrue(after.isRead(source.feeds[2]))
    }

    func testDefaultReadCutoffUsesShanghaiMidnightAndKeepsIndividualMarkers() throws {
        let firstUnread = try XCTUnwrap(ISO8601DateFormatter().date(from: "2025-11-25T16:00:00Z"))
        let articles = source("News", titles: ["Old", "At midnight", "Already read"]).feeds
        articles[0].datePosted = firstUnread.addingTimeInterval(-1)
        articles[1].datePosted = firstUnread
        let marked = articles[2].url.absoluteString
        let state = FeedReadState(urls: [marked], cutoff: nil)
        XCTAssertEqual(articles.map(state.isRead), [true, false, true])
        XCTAssertEqual(Set(state.markingRead(articles)), [articles[1].url.absoluteString, marked])
    }

    func testOldNonGregorianDefaultsDoNotMarkAllNewPostsReadOrReopenOldOnes() throws {
        let articles = source("News", titles: ["Old", "New", "Already read"]).feeds
        articles[0].datePosted = try XCTUnwrap(ProductCalendar.date(from: "2024-01-01"))
        articles[1].datePosted = try XCTUnwrap(ProductCalendar.date(from: "2026-01-01"))
        let marked = articles[2].url.absoluteString
        let calendars: [Calendar.Identifier] = [
            .buddhist, .chinese, .coptic, .ethiopicAmeteMihret, .ethiopicAmeteAlem,
            .hebrew, .indian, .islamic, .islamicCivil, .islamicTabular, .islamicUmmAlQura,
            .japanese, .persian, .republicOfChina,
        ]
        for identifier in calendars {
            for offset in [-12, 8, 14] {
                var device = Calendar(identifier: identifier)
                device.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: offset * 3600))
                let saved = device.date(from: DateComponents(year: 2025, month: 11, day: 26))
                let state = FeedReadState(urls: [marked], cutoff: saved)
                XCTAssertEqual(articles.map(state.isRead), [true, false, true], "\(identifier) GMT\(offset)")
            }
        }
    }

    func testAStoredCutoffKeepsItsOriginalInstant() throws {
        let articles = source("News", titles: ["Before", "At cutoff"]).feeds
        for value in ["2025-11-26T08:00:00Z", "2026-08-09T03:02:01Z"] {
            let saved = try XCTUnwrap(ISO8601DateFormatter().date(from: value))
            articles[0].datePosted = saved.addingTimeInterval(-1)
            articles[1].datePosted = saved
            let state = FeedReadState(urls: [], cutoff: saved)
            XCTAssertEqual(articles.map(state.isRead), [true, false])
        }
    }

    @MainActor
    func testRefreshSkipsHiddenSourcesIncludingChangesDuringLoading() async throws {
        let sources = ["Hidden", "Library", "News"].map { source($0) }
        var selection = FeedSelection()
        selection.setVisible(false, name: "Hidden")
        var requests: [String] = []
        try await Feed.refresh(sources: sources, selection: { selection }) { source in
            requests.append(source.name)
            selection.setVisible(false, name: "News")
        }
        XCTAssertEqual(requests, ["Library"])

        selection.setVisible(false, name: "Library")
        try await Feed.refresh(sources: sources, selection: { selection }) { _ in
            XCTFail("No article requests are needed when all sources are hidden")
        }
    }

    @MainActor
    func testRetrySkipsSuccessfulHiddenAndRetiredSources() async throws {
        let first = source("Library", titles: ["Saved"])
        let second = source("Campus")
        let retired = source("Retired")
        let successful = source("News")
        let failed = Set([first.url, second.url, retired.url])
        var selection = FeedSelection()
        var reads: [URL] = []
        try await Feed.refresh(sources: [successful, first, second], only: failed, selection: { selection }) { item in
            reads.append(item.url)
            selection.setVisible(false, name: second.name)
        }
        XCTAssertEqual(reads, [first.url])
        XCTAssertEqual(first.feeds.map(\.title), ["Saved"])

        try await Feed.refresh(sources: [first, successful], only: [], selection: { selection }) { _ in
            XCTFail("An empty retry cannot broaden into a full refresh")
        }
    }

    @MainActor
    func testRetryCannotStartAnotherReadAfterAnAccountOrStoreChange() async throws {
        let sources = ["News", "Library"].map { source($0) }
        var current = true
        var reads: [URL] = []
        do {
            try await Feed.refresh(
                sources: sources, only: Set(sources.map(\.url)), selection: { FeedSelection() },
                isCurrent: { current }
            ) { source in
                reads.append(source.url)
                current = false
            }
            XCTFail("A retry belongs to the session and store that started it")
        } catch is CancellationError {}
        XCTAssertEqual(reads, [sources[0].url])
    }

    func testFailuresFollowTheCurrentNamesAndSelectionWithoutRemovingCachedArticles() {
        let news = source("News", titles: ["Saved"])
        let other = source("Other")
        let healthy = source("Campus")
        var selection = FeedSelection()
        func reader(_ selected: FeedSource? = nil) -> FeedReader {
            FeedReader(sources: [news, other, healthy], selection: selection, selectedURL: selected?.url, search: "")
        }
        var failed = FeedFailures()
        failed.record([news.url, other.url], retrying: nil)
        XCTAssertEqual(failed.affected(in: reader()).map(\.url), [news.url, other.url])
        XCTAssertEqual(failed.affected(in: reader(other)).map(\.url), [other.url])
        XCTAssertTrue(failed.affected(in: reader(healthy)).isEmpty)
        selection.setVisible(false, name: other.name)
        news.name = "Renamed"
        let shown = failed.affected(in: reader())
        XCTAssertEqual(shown.map(\.name), ["Renamed"])
        XCTAssertTrue(FeedFailures.message(for: shown)?.contains("Renamed") == true)
        XCTAssertEqual(reader().articles.map(\.title), ["Saved"])

        failed.record([healthy.url], retrying: [news.url])
        XCTAssertEqual(failed.urls, [other.url])
        XCTAssertNil(FeedFailures.message(for: failed.affected(in: reader())))
        selection.setVisible(true, name: other.name)
        XCTAssertEqual(failed.affected(in: reader()).map(\.url), [other.url])
        failed.record([], retrying: nil)
        XCTAssertTrue(failed.urls.isEmpty)
    }

    @MainActor
    func testOneFailedFeedStillRefreshesTheRestAndReportsTheFailure() async throws {
        let sources = ["Library", "News"].map { source($0) }
        var requests: [String] = []
        do {
            try await Feed.refresh(sources: sources, selection: { FeedSelection() }) { source in
                requests.append(source.name)
                if source.name == "Library" { throw URLError(.timedOut) }
            }
            XCTFail("The reader must offer a retry")
        } catch let error as FeedRefreshFailure {
            XCTAssertEqual(error.failures.map(\.url), [sources[0].url])
            XCTAssertEqual((error.failures.first?.error as? URLError)?.code, .timedOut)
        }
        XCTAssertEqual(requests, ["Library", "News"])
    }

    @MainActor
    func testCancellationStopsFurtherArticleRequests() async throws {
        let sources = ["Library", "News"].map { source($0) }
        let task = Task { @MainActor in
            try await Feed.refresh(sources: sources, selection: { FeedSelection() }) { source in
                XCTAssertEqual(source.name, "Library")
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        do {
            try await task.value
            XCTFail("Cancellation should propagate to the caller")
        } catch is CancellationError {}
    }

    @MainActor
    func testCancelledSourceDoesNotBecomeARefreshErrorOrStartTheNextRead() async throws {
        let sources = ["Library", "News"].map { source($0) }
        var requests: [String] = []
        do {
            try await Feed.refresh(sources: sources, selection: { FeedSelection() }) { source in
                requests.append(source.name)
                throw CancellationError()
            }
            XCTFail("A change of store must stop the refresh")
        } catch is CancellationError {}
        XCTAssertEqual(requests, ["Library"])
    }

    @MainActor
    func testCatalogOnlyRefreshMakesOneRequestAndPreservesArticlesOnInvalidResponse() async throws {
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let session = MockURLProtocol.mockSession()
        let context = try makeContext()
        let entry: [String: Any] = [
            "url": "https://example.test/news.xml", "locales": ["zh": "News"],
            "icons": ["sf-symbols": "newspaper"], "color": "#7676D0",
        ]
        MockURLProtocol.stubJSON(["sources": [entry]])
        let sources = try await FeedSource.update(from: catalogURL, session: session, context: context)
        XCTAssertEqual(MockURLProtocol.capturedRequests.compactMap(\.url), [catalogURL])
        let news = try XCTUnwrap(sources.first)
        XCTAssertEqual(news.image, "newspaper")
        let article = Feed(title: "Existing article", keywords: [], datePosted: cutoff,
                           url: URL(string: "https://example.test/article")!)
        context.insert(article)
        article.source = news
        try context.save()

        var renamed = entry
        renamed["locales"] = ["zh": "Renamed"]
        let invalid: [String: Any] = ["url": "/relative", "locales": ["zh": "Invalid"]]
        let errors: [(Any, Int)] = [
            (["sources": [renamed, invalid]], 200),
            (["sources": [renamed, renamed]], 200),
            (["unexpected": []], 200),
            (["sources": [renamed]], 503),
        ]
        for (data, status) in errors {
            MockURLProtocol.stubJSON(data, statusCode: status)
            do {
                _ = try await FeedSource.update(from: catalogURL, session: session, context: context)
                XCTFail("An invalid catalog must not overwrite cached sources")
            } catch {
                XCTAssertEqual(news.name, "News")
                XCTAssertEqual(news.feeds.map(\.title), ["Existing article"])
                XCTAssertEqual(try context.fetchCount(FetchDescriptor<FeedSource>()), 1)
                XCTAssertFalse(context.hasChanges)
            }
        }
    }

    @MainActor
    func testDetachedSourceCannotImportArticlesIntoAnUnrelatedStore() async throws {
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let news = source("News")
        do {
            try await Feed.update(for: news, session: MockURLProtocol.mockSession())
            XCTFail("A source needs its own store before an import")
        } catch is CancellationError {}
        XCTAssertTrue(MockURLProtocol.capturedRequests.isEmpty)
        XCTAssertTrue(news.feeds.isEmpty)
    }

    @MainActor
    func testArticleRefreshImportsRSSAndAtomWithoutFabricatingLinksOrOverwritingOnFailure() async throws {
        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        let session = MockURLProtocol.mockSession()
        let context = try makeContext()
        let news = source("News")
        context.insert(news)
        let rss = Data("""
        <rss version="2.0"><channel><title>News</title><link>https://example.test</link>
          <description>News</description>
          <item><title>News item</title><link>https://example.test/one</link></item>
          <item><title>Missing link</title></item>
          <item><title>Invalid link</title><link>file:///etc/example</link></item>
        </channel></rss>
        """.utf8)
        MockURLProtocol.stubData(rss, contentType: "application/rss+xml")
        try await Feed.update(for: news, session: session)
        XCTAssertEqual(news.feeds.map(\.title), ["News item"])

        let atom = Data("""
        <feed xmlns="http://www.w3.org/2005/Atom"><title>News</title>
          <entry><title>Second item</title>
            <link rel="self" href="https://example.test/two.atom"/>
            <link rel="alternate" href="https://example.test/two"/>
          </entry>
          <entry><title>Default link</title><link href="https://example.test/three"/></entry>
          <entry><title>Self only</title><link rel="self" href="https://example.test/self.atom"/></entry>
          <entry><title>Missing link</title></entry>
        </feed>
        """.utf8)
        MockURLProtocol.stubData(atom, contentType: "application/atom+xml")
        try await Feed.update(for: news, session: session)
        XCTAssertEqual(news.feeds.map { $0.url.lastPathComponent }.sorted(), ["one", "three", "two"])
        XCTAssertEqual(MockURLProtocol.capturedRequests.compactMap(\.url), [news.url, news.url])

        MockURLProtocol.stubData(rss, statusCode: 503, contentType: "application/rss+xml")
        do {
            try await Feed.update(for: news, session: session)
            XCTFail("HTTP failures must not be imported as articles")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .badServerResponse)
        }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Feed>()), 3)
    }

    @MainActor
    private func makeContext() throws -> ModelContext {
        let schema = Schema([FeedSource.self, Feed.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func source(_ name: String, titles: [String] = [], path: String? = nil) -> FeedSource {
        let url = URL(string: "https://example.test/")!.appendingPathComponent(path ?? name)
        let source = FeedSource(url: url, name: name)
        source.feeds = titles.enumerated().map { index, title in
            let article = Feed(title: title, keywords: [], datePosted: cutoff.addingTimeInterval(Double(index)),
                               url: url.appendingPathComponent(String(index)))
            article.source = source
            return article
        }
        return source
    }
}
