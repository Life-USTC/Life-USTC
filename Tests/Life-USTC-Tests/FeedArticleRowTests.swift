import SwiftUI
import UIKit
import XCTest
@testable import Life_USTC

final class FeedArticleRowTests: XCTestCase {
    @MainActor
    func testThumbnailLoadingSuccessAndFailureKeepTheTextInPlace() throws {
        let feed = story()
        let image = Image(systemName: "graduationcap.fill")
        for width: CGFloat in [280, 660] {
            let loading = try render(feed, .empty, width: width)
            let loaded = try render(feed, .success(image), width: width)
            let failed = try render(feed, .failure(URLError(.timedOut)), width: width)
            if width == 280 {
                try keep(loading, "loading")
                try keep(loaded, "loaded")
                try keep(failed, "failed")
            }
            let text = try textColumn(loading)
            for result in [loaded, failed] {
                XCTAssertEqual(result.size, loading.size)
                XCTAssertEqual(try textColumn(result), text)
                XCTAssertNotEqual(try XCTUnwrap(result.pngData()), try XCTUnwrap(loading.pngData()))
            }
        }
    }

    @MainActor
    func testTextOnlyStoriesAndAccessibilitySizesSkipThePicture() throws {
        let feed = story()
        let large = try render(feed, .empty, size: .accessibility5, thumbnail: false)
        try keep(large, "accessibility")
        feed.imageURL = nil
        let withoutURL = try render(feed, .empty, size: .accessibility5, thumbnail: false)
        XCTAssertEqual(large.pngData(), withoutURL.pngData())

        let plain = try render(feed, .empty, thumbnail: false)
        feed.imageURL = URL(string: "images/relative.jpg")
        let relative = try render(feed, .empty, thumbnail: false)
        XCTAssertEqual(plain.pngData(), relative.pngData())
        XCTAssertGreaterThan(large.size.height, plain.size.height)
    }

    @MainActor
    func testLongSourceAndTimeWrapAtTheLargestStandardSize() throws {
        let feed = story()
        feed.title = "News"
        let narrow = try render(feed, .empty, width: 280, size: .xxxLarge)
        try keep(narrow, "large-source")
        let wide = try render(feed, .empty, width: 800, size: .xxxLarge)
        XCTAssertGreaterThan(narrow.size.height, wide.size.height)
    }

    @MainActor
    func testReplacingThePictureRemountsItsViewOnTheSameStory() async throws {
        let feed = story()
        let first = try XCTUnwrap(feed.imageURL)
        let second = try XCTUnwrap(URL(string: "https://example.test/replacement.jpg"))
        let original = expectation(description: "Original thumbnail mounted")
        let updated = expectation(description: "Replacement thumbnail mounted")
        let row = FeedArticleRow(feed: feed, isRead: false) { url in
            Color.clear.onAppear {
                if url == first { original.fulfill() }
                if url == second { updated.fulfill() }
            }
        }
        let host = UIHostingController(rootView: row.dynamicTypeSize(.large))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 800))
        defer { window.isHidden = true; window.rootViewController = nil }
        window.rootViewController = host
        window.makeKeyAndVisible()
        await fulfillment(of: [original], timeout: 2)

        // An upsert replaces the image URL without replacing the article or its list row.
        feed.imageURL = second
        await fulfillment(of: [updated], timeout: 2)
    }

    @MainActor
    private func story() -> Feed {
        let item = Feed(
            title: "Opening hours for the library and student study spaces 自习室开放时间",
            keywords: [], datePosted: Date(timeIntervalSince1970: 1_600_000_000),
            url: URL(string: "https://example.test/story")!,
            imageURL: URL(string: "https://example.test/image.jpg")
        )
        item.source = FeedSource(url: URL(string: "https://example.test/rss")!, name: "少年班学院（公众号）")
        return item
    }

    @MainActor
    private func render(
        _ feed: Feed, _ phase: AsyncImagePhase, width: CGFloat = 280, size: DynamicTypeSize = .large,
        thumbnail: Bool = true
    ) throws -> UIImage {
        var requests: [URL] = []
        let row = FeedArticleRow(feed: feed, isRead: false) { url in
            requests.append(url)
            return FeedView.thumbnail(phase)
        }
        let renderer = ImageRenderer(content: row
            .frame(width: width)
            .background(Color.white)
            .environment(\.colorScheme, .light)
            .environment(\.layoutDirection, .leftToRight)
            .environment(\.dynamicTypeSize, size)
            .environment(\.locale, Locale(identifier: "en"))
        )
        renderer.scale = 2
        let output = try XCTUnwrap(renderer.uiImage)
        XCTAssertEqual(output.size.width, width)
        XCTAssertEqual(Set(requests), thumbnail ? Set([try XCTUnwrap(feed.imageURL)]) : [])
        return output
    }

    private func keep(_ image: UIImage, _ name: String) throws {
        let attachment = XCTAttachment(data: try XCTUnwrap(image.pngData()), uniformTypeIdentifier: "public.png")
        attachment.name = "feed-row-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func textColumn(_ image: UIImage) throws -> Data {
        let cg = try XCTUnwrap(image.cgImage)
        let area = CGRect(x: 0, y: 0, width: image.size.width - 88, height: image.size.height)
            .applying(CGAffineTransform(scaleX: image.scale, y: image.scale))
        return try XCTUnwrap(UIImage(cgImage: try XCTUnwrap(cg.cropping(to: area))).pngData())
    }
}
