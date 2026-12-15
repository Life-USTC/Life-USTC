//
//  FeedSource.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/8/24.
//

import SwiftData
import SwiftUI

@Model
final class FeedSource {
    var feeds: [Feed] = []

    @Attribute(.unique) var url: URL
    var name: String
    var detailText: String?
    var image: String?  // sf symbol
    var colorHex: String?

    var color: Color {
        if let hex = colorHex {
            return Color(hex: hex)
        }
        return Color.fromSeed(name)
    }

    init(
        url: URL,
        name: String,
        detailText: String? = nil,
        image: String? = nil,
        colorHex: String? = nil
    ) {
        self.url = url
        self.name = name
        self.detailText = detailText
        self.image = image
        self.colorHex = colorHex
    }
}

extension FeedSource {
    @MainActor
    @discardableResult
    static func update() async throws -> [FeedSource] {
        guard !SwiftDataStack.isPresentingDemo else { return [] }
        return try await update(
            from: SchoolSystem.current.remoteFeedURL,
            session: .shared,
            context: SwiftDataStack.modelContext
        )
    }

    @MainActor
    static func update(from url: URL, session: URLSession, context: ModelContext) async throws -> [FeedSource] {
        // Validate the complete catalog before changing any cached sources.
        let catalog = try await FeedCatalog.load(from: url, session: session)
        try Task.checkCancellation()
        let sources = try catalog.map { entry in
            let sourceURL = entry.url
            return try context.upsert(
                predicate: #Predicate<FeedSource> { $0.url == sourceURL },
                update: { source in
                    source.name = entry.locales.zh
                    source.detailText = entry.description
                    source.image = entry.icons?.symbol
                    source.colorHex = entry.color
                },
                create: {
                    FeedSource(
                        url: sourceURL,
                        name: entry.locales.zh,
                        detailText: entry.description,
                        image: entry.icons?.symbol,
                        colorHex: entry.color
                    )
                },
                save: false
            )
        }
        if !sources.isEmpty { try context.save() }
        return sources
    }
}
