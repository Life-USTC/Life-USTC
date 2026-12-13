import Foundation

struct FeedSelection: RawRepresentable, Equatable {
    // Keep the original JSON array so existing settings survive upgrades and downgrades.
    static let key = "feedSourceNameListToRemove"
    private var hidden: Set<String> = []

    init() {}

    init?(rawValue: String) {
        guard let names = [String](rawValue: rawValue) else { return nil }
        hidden = Set(names)
    }

    var rawValue: String { hidden.sorted().rawValue }

    static var current: FeedSelection {
        guard let raw = UserDefaults.standard.string(forKey: key) else { return FeedSelection() }
        return FeedSelection(rawValue: raw) ?? FeedSelection()
    }

    func shows(_ name: String) -> Bool { !hidden.contains(name) }

    mutating func setVisible(_ visible: Bool, name: String) {
        if visible {
            hidden.remove(name)
        } else {
            hidden.insert(name)
        }
    }
}

struct FeedReader {
    let sources: [FeedSource]
    let selected: FeedSource?
    let articles: [Feed]

    init(sources: [FeedSource], selection: FeedSelection, selectedURL: URL?, search: String) {
        let visible = sources.filter { selection.shows($0.name) }
        self.sources = visible
        let selected = visible.first { $0.url == selectedURL }
        self.selected = selected

        let keywords = search.lowercased().split(whereSeparator: \.isWhitespace)
        let candidates = selected?.feeds ?? visible.flatMap(\.feeds)
        let matches = keywords.isEmpty ? candidates : candidates.filter { article in
            let title = article.title.lowercased()
            let name = article.source?.name.lowercased() ?? ""
            return keywords.allSatisfy { title.contains($0) || name.contains($0) }
        }
        articles = matches.sorted {
            if $0.datePosted == $1.datePosted { return $0.url.absoluteString < $1.url.absoluteString }
            return $0.datePosted > $1.datePosted
        }
    }
}

/// Keep failed URLs independently of names, which can change on a catalog refresh.
struct FeedFailures {
    private(set) var urls = Set<URL>()

    mutating func record(_ failures: Set<URL>, retrying requested: Set<URL>?) {
        if let requested {
            urls.subtract(requested)
            urls.formUnion(failures.intersection(requested))
        } else {
            urls = failures
        }
    }

    func affected(in reader: FeedReader) -> [FeedSource] {
        if let selected = reader.selected { return urls.contains(selected.url) ? [selected] : [] }
        return reader.sources.filter { urls.contains($0.url) }
    }

    static func message(for sources: [FeedSource]) -> String? {
        guard let first = sources.first else { return nil }
        if sources.count == 1 {
            return String(format: NSLocalizedString("Couldn’t refresh %@.", comment: "Feed source"), first.name)
        }
        return String(format: NSLocalizedString("Couldn’t refresh %d sources.", comment: "Feed sources"), sources.count)
    }
}

struct FeedReadState {
    private let urls: Set<String>
    private let cutoff: Date

    init(urls: [String], cutoff: Date?) {
        self.urls = Set(urls)
        self.cutoff = cutoff ?? Calendar.current.date(from: DateComponents(year: 2025, month: 11, day: 26)) ?? .distantPast
    }

    func isRead(_ feed: Feed) -> Bool {
        feed.datePosted < cutoff || urls.contains(feed.url.absoluteString)
    }

    func markingRead(_ articles: [Feed]) -> [String] {
        Array(urls.union(articles.lazy.filter { !isRead($0) }.map { $0.url.absoluteString }))
    }
}
