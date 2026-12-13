//
//  Feed.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2022/12/15.
//

import FeedKit
import Foundation
import SwiftData
import SwiftUI

@Model
final class Feed {
    @Relationship(deleteRule: .cascade, inverse: \FeedSource.feeds) var source: FeedSource?

    var title: String
    var keywords: Set<String>
    var detailText: String?
    var datePosted: Date
    @Attribute(.unique) var url: URL
    var imageURL: URL?
    var colorHex: String?

    var color: Color {
        if let hex = colorHex {
            return Color(hex: hex)
        }
        return source?.color ?? Color.fromSeed(title)
    }

    init(
        title: String,
        keywords: Set<String>,
        detailText: String? = nil,
        datePosted: Date,
        url: URL,
        imageURL: URL? = nil,
        colorHex: String? = nil
    ) {
        self.title = title
        self.keywords = keywords
        self.detailText = detailText
        self.datePosted = datePosted
        self.url = url
        self.imageURL = imageURL
        self.colorHex = colorHex
    }
}

extension Feed {
    @MainActor
    static func update() async throws {
        let sources = try await FeedSource.update()
        try await refresh(sources: sources, selection: { .current }) { source in
            try await update(for: source, session: .shared, context: SwiftDataStack.modelContext)
        }
    }

    @MainActor
    static func refresh(
        sources: [FeedSource],
        selection: () -> FeedSelection,
        load: (FeedSource) async throws -> Void
    ) async throws {
        var failure: Error?
        for source in sources {
            try Task.checkCancellation()
            // A source can be switched off while the previous request is in flight.
            guard selection().shows(source.name) else { continue }
            do {
                try await load(source)
            } catch {
                if failure == nil { failure = error }
            }
        }
        try Task.checkCancellation()
        if let failure { throw failure }
    }

    @MainActor
    static func update(for source: FeedSource, session: URLSession, context: ModelContext) async throws {
        let data = try await session.feedData(from: source.url)
        let parsed = await withCheckedContinuation { continuation in
            FeedParser(data: data).parseAsync { continuation.resume(returning: $0) }
        }
        try Task.checkCancellation()
        let result = try parsed.get()

        let articles: [Article]
        if let items = result.rssFeed?.items {
            articles = items.compactMap(Article.init(item:))
        } else if let entries = result.atomFeed?.entries {
            articles = entries.compactMap(Article.init(entry:))
        } else {
            return
        }

        for article in articles {
            let url = article.url
            try context.upsert(
                predicate: #Predicate<Feed> { $0.url == url },
                update: { feed in
                    feed.title = article.title
                    feed.keywords = article.keywords
                    feed.detailText = article.detail
                    if let date = article.date { feed.datePosted = date }
                    feed.imageURL = article.imageURL
                    feed.colorHex = source.colorHex
                    feed.source = source
                },
                create: {
                    let feed = Feed(
                        title: article.title,
                        keywords: article.keywords,
                        detailText: article.detail,
                        datePosted: article.date ?? Date(),
                        url: url,
                        imageURL: article.imageURL,
                        colorHex: source.colorHex
                    )
                    feed.source = source
                    return feed
                },
                save: false
            )
        }
        if !articles.isEmpty { try context.save() }
    }
}

private struct Article {
    let url: URL
    let title: String
    let keywords: Set<String>
    let detail: String?
    let date: Date?
    let imageURL: URL?

    init?(item: RSSFeedItem) {
        guard let link = item.link, let url = URL(string: link), FeedCatalog.isWebURL(url),
              let title = item.title, !title.isEmpty else { return nil }
        self.url = url
        self.title = title
        keywords = Set(item.categories?.compactMap { $0.value } ?? [])
        detail = item.description
        date = item.pubDate
        if let attributes = item.enclosure?.attributes, attributes.type == "image/jpeg", let image = attributes.url {
            imageURL = URL(string: image)
        } else {
            imageURL = nil
        }
    }

    init?(entry: AtomFeedEntry) {
        guard let link = entry.links?.first?.attributes?.href, let url = URL(string: link), FeedCatalog.isWebURL(url),
              let title = entry.title, !title.isEmpty else { return nil }
        self.url = url
        self.title = title
        keywords = Set(entry.categories?.compactMap { $0.attributes?.label } ?? [])
        detail = entry.summary?.value
        date = entry.updated
        imageURL = nil
    }
}
