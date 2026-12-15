//
//  USTCBlackboardService.swift
//  Life@USTC
//
//  Typed service client for bb.ustc.edu.cn (Blackboard).
//  Requires an authenticated URLSession (cookies set by CAS+BB login).
//

import Foundation
import LifeClientCore

private let logger = AppLogger.logger(for: "USTCBlackboard")

/// Provides typed access to bb.ustc.edu.cn APIs.
struct USTCBlackboardService {
    let session: URLSession
    private var connection: ClientCoreSchool { ClientCoreSchool(session: session) }

    init(session: URLSession = .shared) {
        self.session = session
    }

    func establishSession() async throws -> Bool {
        try await connection.establishBlackboardSession()
    }

    // MARK: - Calendar Events (Homework)

    /// Fetch homework/calendar events from Blackboard.
    func fetchCalendarEvents() async throws -> [USTCBlackboardSelectedCalendarEvent] {
        let data = try await connection.fetchBlackboardEvents()
        let events = try USTCBlackboard.parseSelectedCalendarEvents(data)
        // The shared parser also returns no rows for an object. An error envelope is not an empty calendar.
        if events.isEmpty {
            guard let array = try JSONSerialization.jsonObject(with: data) as? [Any], array.isEmpty else {
                throw BaseError.runtimeError("Unexpected Blackboard calendar response")
            }
        }
        logger.debug("Fetched \(events.count) BB calendar events")
        return events
    }

    private static let calendarDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        formatter.timeZone = TimeZone(abbreviation: "UTC")
        return formatter
    }()

    static func parseDate(_ raw: String) -> Date? {
        calendarDateFormatter.date(from: raw)
    }
}
