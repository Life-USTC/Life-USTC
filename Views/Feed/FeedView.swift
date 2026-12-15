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

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationLink {
            Browser(url: feed.url, title: LocalizedStringKey(stringLiteral: feed.title))
                .onAppear(perform: markRead)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    metadata
                    Text(feed.title)
                        .font(.body.weight(isRead ? .regular : .semibold))
                        .foregroundStyle(isRead ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let imageURL = feed.imageURL, !dynamicTypeSize.isAccessibilitySize {
                    AsyncImage(url: imageURL) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                                .frame(width: 88, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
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

    private var metadata: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))

        return layout {
            HStack(spacing: 6) {
                if !isRead { Circle().fill(.tint).frame(width: 7, height: 7) }
                if let name = feed.source?.name { Text(name) }
            }
            Text(feed.datePosted.formatted(.relative(presentation: .named)))
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
}
