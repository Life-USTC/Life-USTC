import Foundation

extension ServerBusDayType {
    init(on date: Date) {
        switch ProductCalendar.calendar.component(.weekday, from: date) {
        case 1: self = .sunday
        case 7: self = .saturday
        default: self = .weekday
        }
    }
}

extension ServerBusNextResponse {
    /// The first row can be a future service from a different timetable version.
    var boardingOptions: [ServerBusDeparture] {
        guard let first = nextDeparture, first.canBoard else { return [] }
        var options = [first]
        for trip in departures where trip.canBoard && trip.serviceDate == first.serviceDate {
            if !options.contains(where: { $0.id == trip.id }) { options.append(trip) }
            if options.count == 3 { break }
        }
        return options
    }
}

extension ServerBusDeparture {
    func serviceDayTitle(locale: Locale) -> String? {
        guard let serviceDate else { return nil }
        let parser = Date.ISO8601FormatStyle(timeZone: ProductCalendar.timeZone).year().month().day()
        // A manually selected Sunday timetable on a Friday is a preview, not a Friday service.
        guard let date = try? parser.parse(serviceDate), date.formatted(parser) == serviceDate,
              ServerBusDayType(on: date) == dayType else { return nil }
        let style = Date.FormatStyle(locale: locale, calendar: ProductCalendar.calendar, timeZone: ProductCalendar.timeZone)
            .weekday(.abbreviated).month(.abbreviated).day().year()
        return date.formatted(style)
    }

    var departureClock: String {
        guard let departureTime, !departureTime.isEmpty else { return "Unknown time".localized }
        return (departureEstimated ? "~" : "") + departureTime
    }

    var arrivalClock: String {
        guard let arrivalTime, !arrivalTime.isEmpty else { return "Unknown time".localized }
        let clock = (arrivalEstimated ? "~" : "") + arrivalTime
        return arrivesNextDay ? String(format: "%@ next day".localized, clock) : clock
    }

    var arrivesNextDay: Bool {
        guard let departureAtMs, let arrivalAtMs, arrivalAtMs > departureAtMs else { return false }
        let departure = Date(timeIntervalSince1970: Double(departureAtMs) / 1000)
        let arrival = Date(timeIntervalSince1970: Double(arrivalAtMs) / 1000)
        return ProductCalendar.dayStart(arrival) == ProductCalendar.addingDays(1, to: ProductCalendar.dayStart(departure))
    }
}
