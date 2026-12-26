import Foundation

struct ServerBusTripInfo: Codable {
    let title: String
    let sourceUrl: String
    let extra: Bool
    let added: Bool
    let boarding: String?
    let via: String?
}

struct ServerBusOperatingService: Decodable {
    struct Table: Decodable {
        let title: String
        let from: String
        let until: String?
        let url: String
        let extra: Bool
        let boarding: String?
        let pattern: String
        let routeIds: [Int]
    }

    let date: String
    let dayType: ServerBusDayType
    let status: String
    let season: String?
    let kind: String?
    let sourceUrl: String?
    let tables: [Table]

    func isSuspended(routes: [ServerBusRoute]) -> Bool {
        if status == "suspended" { return true }
        guard status == "scheduled", !routes.isEmpty else { return false }
        let suspended = Set(tables.filter { $0.pattern == "off" }.flatMap(\.routeIds))
        return routes.allSatisfy { suspended.contains($0.id) }
    }
}

extension ServerClient {
    func fetchBusService(date: String?, versionKey: String?) async throws -> ServerCampusBusTimetable {
        do {
            let result: ServerCampusBusTimetable = try await request(.busCalendar(serviceDate: date, versionKey: versionKey))
            guard result.service?.date == date else { throw ServerError.decodingError(URLError(.cannotParseResponse)) }
            return result
        } catch ServerError.notFound {
            // Older deployments have no service calendar. The UI labels this as a preview.
            return try await fetchCampusBusTimetable(versionKey: versionKey)
        }
    }

    func fetchCalendarDepartures(_ query: ServerBusNextQuery) async throws -> ServerBusNextResponse {
        do {
            return try await request(.busCalendarNext(query))
        } catch ServerError.notFound {
            return try await fetchNextBuses(query)
        }
    }
}
