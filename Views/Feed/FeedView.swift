//
//  FeedView.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2022/12/22.
//

import Reeeed
import SwiftUI

struct FeedView: View {
    let feed: Feed
    let isRead: Bool
    let markRead: () -> Void

    var body: some View {
        NavigationLink {
            Browser(url: feed.url, title: LocalizedStringKey(stringLiteral: feed.title))
                .onAppear(perform: markRead)
        } label: {
            FeedArticleRow(feed: feed, isRead: isRead) { url in
                AsyncImage(url: url) { phase in
                    Self.thumbnail(phase)
                }
            }
        }
        .accessibilityIdentifier("feed.article")
        .accessibilityValue(isRead ? Text("") : Text("Unread"))
        .contextMenu {
            ShareLink(item: feed.url) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        } preview: {
            ReeeederView(url: feed.url)
                .frame(width: 350, height: 600)
        }
    }

    @ViewBuilder
    static func thumbnail(_ phase: AsyncImagePhase) -> some View {
        if let image = phase.image {
            image.resizable().scaledToFill()
        } else if phase.error != nil {
            Image(systemName: "photo").foregroundStyle(.secondary)
        }
    }
}

struct FeedArticleRow<Thumbnail: View>: View {
    let feed: Feed
    let isRead: Bool
    let thumbnail: (URL) -> Thumbnail

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                metadata
                Text(feed.title)
                    .font(.body.weight(isRead ? .regular : .semibold))
                    .foregroundStyle(isRead ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let url = feed.imageURL, FeedCatalog.isWebURL(url), !dynamicTypeSize.isAccessibilitySize {
                // Keep the story and the row below it still while the image loads.
                Rectangle()
                    .fill(.quaternary)
                    .frame(width: 88, height: 68)
                    .overlay { thumbnail(url).id(url) }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private var metadata: some View {
        ViewThatFits(in: .horizontal) {
            if !dynamicTypeSize.isAccessibilitySize {
                HStack(spacing: 8) { sourceAndTime }
                    .fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) { sourceAndTime }
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var sourceAndTime: some View {
        HStack(spacing: 6) {
            if !isRead { Circle().fill(.tint).frame(width: 7, height: 7) }
            if let name = feed.source?.name { Text(name) }
        }
        Text(feed.datePosted, format: .relative(presentation: .named))
    }
}
