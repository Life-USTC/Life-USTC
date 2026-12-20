import Foundation

enum ServerContentRoute: Hashable, Identifiable {
    case course(Int), section(Int), teacher(Int)
    case youngEvent(String), organizer(String), comment(String), publicProfile(String)
    case publication(String), publicationSources
    case todos, homeworks, exams, calendar
    case workspace, campus, catalog, activities, activityCalendar, organizers, subscriptions
    case activitySubscriptions, organizerFollows, notifications

    enum PrimaryDestination: Hashable { case workspace, calendar, campus, activities }

    var primaryDestination: PrimaryDestination {
        switch self {
        case .workspace, .todos, .homeworks, .exams, .subscriptions,
             .activitySubscriptions, .organizerFollows, .notifications: .workspace
        case .calendar: .calendar
        case .activities, .activityCalendar, .organizers, .youngEvent, .organizer: .activities
        case .campus, .catalog, .course, .section, .teacher, .comment, .publicProfile,
             .publication, .publicationSources: .campus
        }
    }

    var opensPrimaryRoot: Bool {
        switch self {
        case .workspace, .campus, .activities, .calendar: true
        default: false
        }
    }

    var id: String { "/" + path + (list.map { "?list=\($0)" } ?? "") }

    /// Only hand off content links on the selected backend. In particular, a
    /// custom-scheme authentication callback must never be forwarded to the web.
    static func websiteURL(for url: URL, baseURL: URL) -> URL? {
        guard let source = URLComponents(url: url, resolvingAgainstBaseURL: false),
              source.user == nil, source.password == nil else { return nil }
        let roots: Set<String> = ["catalog", "workspace", "news", "community", "campus", "search"]
        if url.scheme?.lowercased() == ServerAuth.callbackScheme {
            guard let host = url.host?.lowercased(), roots.contains(host), source.port == nil,
                  var target = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return nil }
            target.percentEncodedPath = "/" + host + source.percentEncodedPath
            target.percentEncodedQuery = source.percentEncodedQuery
            target.percentEncodedFragment = source.percentEncodedFragment
            return target.url
        }
        guard url.scheme?.lowercased() == baseURL.scheme?.lowercased(),
              url.host?.lowercased() == baseURL.host?.lowercased(), url.port == baseURL.port else { return nil }
        if let first = source.percentEncodedPath.split(separator: "/").first, !roots.contains(String(first)) {
            return nil
        }
        return url
    }

    init?(url: URL, baseURL: URL) {
        guard let web = Self.websiteURL(for: url, baseURL: baseURL),
              let components = URLComponents(url: web, resolvingAgainstBaseURL: false),
              components.fragment == nil else { return nil }
        // Split before decoding so a quoted slash cannot create another route.
        var parts: [String] = []
        for segment in components.percentEncodedPath.split(separator: "/") {
            guard let part = String(segment).removingPercentEncoding,
                  !part.contains("/"), !part.contains("\\"), part != ".", part != ".." else { return nil }
            parts.append(part)
        }
        let query = components.queryItems ?? []
        let plainRoot = query.isEmpty
        let rootPath = parts.joined(separator: "/")
        if query.count == 1, query[0].name == "list" {
            switch (rootPath, query[0].value) {
            case ("catalog/sections", "joined"): self = .subscriptions
            case ("catalog/young-events", "tracked"): self = .activitySubscriptions
            case ("catalog/young-organizers", "following"): self = .organizerFollows
            default: return nil
            }
            return
        }
        if plainRoot {
            switch rootPath {
            case "", "workspace", "workspace/overview": self = .workspace; return
            case "workspace/notifications": self = .notifications; return
            case "campus": self = .campus; return
            case "catalog": self = .catalog; return
            case "catalog/young-events": self = .activities; return
            case "catalog/young-events/calendar": self = .activityCalendar; return
            case "catalog/young-organizers", "catalog/young-events/organizers": self = .organizers; return
            case "workspace/subscriptions", "workspace/subscriptions/sections": self = .subscriptions; return
            default: break
            }
        }
        if rootPath == "workspace/subscriptions/activities" {
            if query == [URLQueryItem(name: "manage", value: "organizers")] {
                self = .organizerFollows
                return
            }
            guard query.count <= 1,
                  query.allSatisfy({ $0.name == "view" }) else { return nil }
            let view = query.isEmpty ? "events" : (query[0].value ?? "")
            guard !view.isEmpty else { return nil }
            switch view {
            case "events": self = .activitySubscriptions
            case "organizers": self = .organizerFollows
            case "notifications": self = .notifications
            default: return nil
            }
            return
        }
        guard query.isEmpty, let identifier = parts.last else { return nil }
        switch parts.dropLast().joined(separator: "/") {
        case "catalog/courses":
            guard let id = Self.recordID(identifier) else { return nil }
            self = .course(id)
        case "catalog/sections":
            guard let id = Self.recordID(identifier) else { return nil }
            self = .section(id)
        case "catalog/teachers":
            guard let id = Self.recordID(identifier) else { return nil }
            self = .teacher(id)
        case "catalog/young-organizers", "catalog/young-events/organizers": self = .organizer(identifier)
        case "catalog/young-events":
            guard !["calendar", "organizers"].contains(identifier) else { return nil }; self = .youngEvent(identifier)
        case "community/comments":
            guard identifier != "guide" else { return nil }; self = .comment(identifier)
        case "community/users": self = .publicProfile(identifier)
        case "news": self = identifier == "sources" ? .publicationSources : .publication(identifier)
        case "workspace":
            switch identifier {
            case "todos": self = .todos
            case "homeworks": self = .homeworks
            case "exams": self = .exams
            case "calendar": self = .calendar
            default: return nil
            }
        default: return nil
        }
    }

    private static func recordID(_ value: String) -> Int? {
        guard let id = Int32(value), id > 0, String(id) == value else { return nil }
        return Int(id)
    }

    func url(baseURL: URL) -> URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.percentEncodedPath = "/" + path
        components.queryItems = list.map { [URLQueryItem(name: "list", value: $0)] }
        components.fragment = nil
        return components.url!
    }

    private static func segment(_ value: String) -> String {
        // Match the web directory builder for opaque IDs, including plus signs and colons.
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
        return value.addingPercentEncoding(withAllowedCharacters: allowed)!
    }

    private var list: String? {
        switch self {
        case .subscriptions: "joined"
        case .activitySubscriptions: "tracked"
        case .organizerFollows: "following"
        default: nil
        }
    }

    private var path: String {
        switch self {
        case .course(let id): "catalog/courses/\(id)"
        case .section(let id): "catalog/sections/\(id)"
        case .teacher(let id): "catalog/teachers/\(id)"
        case .youngEvent(let id): "catalog/young-events/\(Self.segment(id))"
        case .organizer(let id): "catalog/young-organizers/\(Self.segment(id))"
        case .comment(let id): "community/comments/\(Self.segment(id))"
        case .publicProfile(let id): "community/users/\(Self.segment(id))"
        case .publication(let id): "news/\(Self.segment(id))"
        case .publicationSources: "news/sources"
        case .todos: "workspace/todos"
        case .homeworks: "workspace/homeworks"
        case .exams: "workspace/exams"
        case .calendar: "workspace/calendar"
        case .workspace: ""
        case .campus: "campus"
        case .catalog: "catalog"
        case .activities: "catalog/young-events"
        case .activityCalendar: "catalog/young-events/calendar"
        case .organizers, .organizerFollows: "catalog/young-organizers"
        case .subscriptions: "catalog/sections"
        case .activitySubscriptions: "catalog/young-events"
        case .notifications: "workspace/notifications"
        }
    }
}
