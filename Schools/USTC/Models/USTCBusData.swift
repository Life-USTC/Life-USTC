//
//  USTCBusData.swift
//  Life@USTC
//
//  Created by Ode on 2023/9/14.
//

import Foundation
import LifeClientCore
import Observation

struct USTCCampus: Identifiable, Decodable, Hashable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double
}

struct USTCRoute: Identifiable, Decodable, Hashable {
    let id: Int
    let campuses: [USTCCampus]

    var description: String {
        let start = campuses.first?.name ?? ""
        let end = campuses.last?.name ?? ""
        return "\(start) → \(end)"
    }
}

struct USTCRouteSchedule: Identifiable, Decodable, Equatable {
    let id: Int
    let route: USTCRoute
    let time: [[String?]]

    /// A different service day is a timetable to browse, even after today's last trip.
    func departures(on day: ServerBusDayType, at now: Date, showDeparted: Bool) -> (rows: [Int], next: Int?, hidden: Bool) {
        let today = day == ServerBusDayType(on: now)
        let calendar = ProductCalendar.calendar
        let clock = calendar.component(.hour, from: now) * 100 + calendar.component(.minute, from: now)
        var rows: [Int] = []
        var next: Int?
        var hidden = false
        var earliest = 2400
        for (index, row) in time.enumerated() {
            guard row.count >= 2, row.count == route.campuses.count else { continue }
            if today, let start = row[0], let departure = CampusTimeRange.hhmm(start[...]) {
                if !showDeparted && departure < clock {
                    hidden = true
                    continue
                }
                if departure >= clock && departure < earliest {
                    earliest = departure
                    next = index
                }
            }
            rows.append(index)
        }
        return (rows, next, hidden)
    }
}

struct USTCBusData: Decodable, Equatable {
    struct Notice: Decodable, Equatable {
        let message: String
        let url: String?
    }

    let campuses: [USTCCampus]
    let routes: [USTCRoute]
    let message: Notice?
    private let weekdays: [USTCRouteSchedule]
    private let saturdays: [USTCRouteSchedule]
    private let sundays: [USTCRouteSchedule]

    private enum CodingKeys: String, CodingKey {
        case campuses, routes, message
        case weekday = "weekday_routes"
        case weekend = "weekend_routes"
        case saturday = "saturday_routes"
        case sunday = "sunday_routes"
    }
}

extension USTCBusData {
    init(from decoder: Decoder) throws {
        let source = try decoder.container(keyedBy: CodingKeys.self)
        campuses = try source.decode([USTCCampus].self, forKey: .campuses)
        routes = try source.decode([USTCRoute].self, forKey: .routes)
        message = try source.decodeIfPresent(Notice.self, forKey: .message)
        weekdays = try source.decode([USTCRouteSchedule].self, forKey: .weekday)
        // Older publications shared one weekend. Explicit empty days still mean no service.
        let weekend = try source.decodeIfPresent([USTCRouteSchedule].self, forKey: .weekend)
        guard let saturday = try source.decodeIfPresent([USTCRouteSchedule].self, forKey: .saturday) ?? weekend,
              let sunday = try source.decodeIfPresent([USTCRouteSchedule].self, forKey: .sunday) ?? weekend else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath, debugDescription: "Incomplete weekend timetable"
            ))
        }
        saturdays = saturday
        sundays = sunday
    }

    /// Public timetable for signed-out readers and server fallback.
    static func fetchFromStatic() async throws -> USTCBusData {
        guard let baseURL = URL(string: Constants.ustcStaticURLPrefix) else { throw URLError(.badURL) }
        let data = try await ClientCoreSchool(session: .shared).fetchStaticBus(baseURL: baseURL)
        return try JSONDecoder().decode(USTCBusData.self, from: data)
    }

    /// Fetch the complete timetable, including all three service-day types.
    static func fetchFromServer() async throws -> USTCBusData {
        let response = try await ServerClient.shared.fetchBusSchedule()
        return USTCBusData(serverResponse: response)
    }

    init(serverResponse response: ServerBusResponse, locale: Locale = .current) {
        func campus(_ stop: ServerBusCampus) -> USTCCampus {
            USTCCampus(id: stop.id, name: campusName(stop, locale: locale),
                       latitude: stop.latitude, longitude: stop.longitude)
        }
        let routes = response.routes.map { route in
            USTCRoute(id: route.id, campuses: route.stops.sorted { $0.stopOrder < $1.stopOrder }.map {
                campus($0.campus)
            })
        }

        func schedules(for day: ServerBusDayType) -> [USTCRouteSchedule] {
            zip(response.routes, routes).map { serverRoute, route in
                let stopOrders = serverRoute.stops.map(\.stopOrder).sorted()
                let times = response.trips.filter { $0.routeId == route.id && $0.dayType == day }
                    .sorted { $0.position < $1.position }
                    .map { trip in
                        stopOrders.map { order in trip.stopTimes.first { $0.stopOrder == order }?.time }
                    }
                return USTCRouteSchedule(id: route.id, route: route, time: times)
            }
        }

        self.init(
            campuses: response.campuses.map(campus),
            routes: routes,
            message: response.notice.map { Notice(message: $0.message ?? "", url: $0.url) },
            weekdays: schedules(for: .weekday),
            saturdays: schedules(for: .saturday),
            sundays: schedules(for: .sunday)
        )
    }

    func schedules(for day: ServerBusDayType) -> [USTCRouteSchedule] {
        switch day {
        case .weekday: weekdays
        case .saturday: saturdays
        case .sunday: sundays
        }
    }
}

@MainActor @Observable
final class USTCBusTimetable {
    private(set) var data: USTCBusData?
    private(set) var failed = false
    @ObservationIgnored private var latestLoad = UUID()

    func load(
        authenticated: Bool = ServerClient.shared.isAuthenticated,
        server: @MainActor () async throws -> USTCBusData = USTCBusData.fetchFromServer,
        fallback: @MainActor () async throws -> USTCBusData = USTCBusData.fetchFromStatic
    ) async {
        guard data == nil, !Task.isCancelled else { return }
        let request = UUID()
        latestLoad = request
        func current() -> Bool { latestLoad == request && !Task.isCancelled }
        failed = false
        if authenticated {
            do {
                let result = try await server()
                guard current() else { return }
                data = result
                return
            } catch {
                guard current() else { return }
                AppLogger.logger(for: "Bus").warning("Server timetable unavailable, trying static timetable")
            }
        }
        do {
            let result = try await fallback()
            guard current() else { return }
            data = result
        } catch {
            if current() { failed = true }
        }
    }
}
