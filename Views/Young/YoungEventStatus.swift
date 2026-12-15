import Foundation

struct YoungModule: Identifiable {
    let id: String
    let code: String
    var title: String { id + "育" }

    // Preserve the original short filter values for older servers.
    static let choices: [YoungModule] = [
        .init(id: "德", code: "d"), .init(id: "智", code: "z"), .init(id: "体", code: "t"),
        .init(id: "美", code: "m"), .init(id: "劳", code: "l"),
    ]

    static func title(_ name: String?, code: String?) -> String? {
        let label = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let code = code?.trimmingCharacters(in: .whitespacesAndNewlines), !code.isEmpty {
            if let known = choices.first(where: { $0.code == code }) { return known.title }
            return label.isEmpty ? code : label
        }
        guard !label.isEmpty else { return nil }
        return choices.first { $0.id == label || $0.code == label }?.title ?? label
    }
}

struct YoungEventStatus {
    enum Activity: String {
        case upcoming = "Upcoming activity"
        case ongoing = "Activity in progress"
        case ended = "Activity ended"
    }

    enum Registration: String {
        case missing = "Source missing"
        case notRequired = "No registration required"
        case upcoming = "Registration has not started"
        case open = "Registration open"
        case closed = "Registration closed"
        case unconfirmed = "Registration availability unknown"
    }

    let activity: Activity?
    let registration: Registration?
    let publication: String?
    let membership: String

    init(_ event: ServerYoungEvent, now: Date) {
        let phase = Self.phase(event, now: now)
        activity = phase
        let source = event.status?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        registration = Self.registration(event, now: now, ended: phase == .ended, source: source)
        // The source also publishes non-registration states such as 学时公示中.
        // An old 报名中 must never become a promise of current availability.
        if source.isEmpty || source.contains("报名") || source == "进行中" || source == "已结束" {
            publication = nil
        } else {
            publication = source
        }
        membership = (event.isActive ? "In source signup list" : "Not in source signup list").localized
    }

    var summary: String {
        if registration == .missing { return Registration.missing.rawValue.localized }
        var facts = [activity?.rawValue.localized, publication].compactMap { $0 }
        // Prefer a published description to a provisional hint in the compact row.
        // The detail view keeps the registration state separate in every case.
        if let registration, publication == nil || (registration != .upcoming && registration != .unconfirmed) {
            let signup = registration.rawValue.localized
            if !facts.contains(signup) { facts.append(signup) }
        }
        return facts.isEmpty ? membership : facts.joined(separator: " · ")
    }

    static func transitions(for event: ServerYoungEvent, now: Date = Date()) -> [Date] {
        let dates = [event.startAt, event.endAt, event.applyStartAt, event.applyEndAt].compactMap { $0 }
        return [now] + Set(dates.filter { $0 > now }).sorted()
    }

    private static func phase(_ event: ServerYoungEvent, now: Date) -> Activity? {
        if let start = event.startAt, let end = event.endAt, start > end { return nil }
        if let end = event.endAt, now >= end { return .ended }
        if let start = event.startAt, now < start { return .upcoming }
        return event.startAt != nil && event.endAt != nil ? .ongoing : nil
    }

    private static func registration(
        _ event: ServerYoungEvent, now: Date, ended: Bool, source: String
    ) -> Registration? {
        if event.sourceMissing == true { return .missing }
        if event.requiresSignup == false { return .notRequired }
        // Young's signup codes are independent of activityStatusCode and source membership.
        if event.signupStatusCode == "28" || source == "报名已结束" { return .closed }
        if event.requiresSignup == nil, (event.signupStatusCode ?? "").isEmpty,
           event.applyStartAt == nil, event.applyEndAt == nil { return nil }
        if ended { return .closed }
        guard let closes = event.applyEndAt else { return .unconfirmed }
        if now >= closes { return .closed }
        guard let opens = event.applyStartAt, opens < closes else { return .unconfirmed }
        if now < opens { return .upcoming }
        return event.isActive && event.requiresSignup == true && event.signupStatusCode == "26"
            ? .open : .unconfirmed
    }
}
