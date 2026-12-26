import Foundation

/// Service dates belong to the campus, independent of the device's time zone.
struct ServerBusCalendar {
    let timetable: ServerCampusBusTimetable
    let date: Date

    static func day(_ date: Date) -> String {
        String(ProductCalendar.dateTimeLabel(for: date).prefix(10))
    }

    static func startTime(for selection: Date?, now: Date = Date()) -> String? {
        guard let selection, !ProductCalendar.calendar.isDate(selection, inSameDayAs: now) else { return nil }
        return day(selection) + "T00:00:00+08:00"
    }

    var dayType: ServerBusDayType { timetable.service?.dayType ?? ServerBusDayType(on: date) }
    var isPreview: Bool {
        guard let service = timetable.service else { return true }
        return service.status == "scheduled" && service.tables.isEmpty
    }

    var runningTrips: [ServerBusTrip] {
        if let service = timetable.service, service.status != "scheduled" { return [] }
        return timetable.trips.filter { $0.dayType == dayType }
    }

    func routes(from origin: Int, to destination: Int) -> [ServerBusRoute] {
        let direction = ServerRecentBusRoute(origin: origin, destination: destination)
        return timetable.routes.filter { direction.isTraversable(in: [$0]) }
    }

    func tables(for routes: [ServerBusRoute]) -> [ServerBusOperatingService.Table] {
        let routeIDs = Set(routes.map(\.id))
        return timetable.service?.tables.filter { !routeIDs.isDisjoint(with: $0.routeIds) } ?? []
    }

    func trips(on routeID: Int, boardingAt origin: Int, showDeparted: Bool, now: Date) -> [ServerBusTrip] {
        let calendar = ProductCalendar.calendar
        let hidePast = !showDeparted && calendar.isDate(date, inSameDayAs: now)
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        return runningTrips.filter { trip in
            guard trip.routeId == routeID else { return false }
            guard hidePast, let clock = ServerBusStopClock.at(campusID: origin, trip: trip) else { return true }
            return clock.minutes >= minute
        }.sorted {
            let left = ServerBusStopClock.at(campusID: origin, trip: $0)?.minutes ?? Int.max
            let right = ServerBusStopClock.at(campusID: origin, trip: $1)?.minutes ?? Int.max
            return left == right ? $0.position < $1.position : left < right
        }
    }

    // Do not draw a line or a boarding point for a service that is off today.
    var mapTimetable: ServerCampusBusTimetable {
        let trips = runningTrips
        let routeIDs = Set(trips.map(\.routeId))
        let routes = timetable.routes.filter { routeIDs.contains($0.id) }
        let stopIDs = Set(routes.flatMap(\.stops).map(\.campus.id))
        return ServerCampusBusTimetable(
            locale: timetable.locale, fetchedAt: timetable.fetchedAt, version: timetable.version,
            availableVersions: timetable.availableVersions, campuses: timetable.campuses.filter { stopIDs.contains($0.id) },
            routes: routes, trips: trips, notice: timetable.notice, service: timetable.service
        )
    }
}
