import SwiftUI

struct ServerBusTravelDatePicker: View {
    let model: ServerBusPlannerModel

    var body: some View {
        HStack {
            DatePicker(selection: Binding(
                get: { model.travelDate ?? model.now },
                set: { date in
                    let today = ProductCalendar.calendar.isDate(date, inSameDayAs: model.now)
                    model.travelDate = today ? nil : ProductCalendar.dayStart(date)
                }
            ), displayedComponents: .date) {
                Text("Travel date (Shanghai)", tableName: "BusCalendar")
            }
            .environment(\.calendar, ProductCalendar.calendar)
            .environment(\.timeZone, ProductCalendar.timeZone)
            .accessibilityIdentifier("bus_service_date")
            if model.travelDate != nil {
                Button("Today") { model.travelDate = nil }.buttonStyle(.borderless)
                    .accessibilityIdentifier("bus_today")
            }
        }
    }
}

struct ServerBusServiceLabel: View {
    let service: ServerBusOperatingService
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch service.status {
            case "unpublished":
                Text("The university has not published a schedule for this date.", tableName: "BusCalendar")
            case "suspended":
                Text("Service is suspended on this date.", tableName: "BusCalendar")
            default:
                switch service.kind {
                case "holiday": Text("Holiday service", tableName: "BusCalendar")
                case "makeup": Text("Make-up workday", tableName: "BusCalendar")
                default:
                    switch service.season {
                    case "summer": Text("Summer break", tableName: "BusCalendar")
                    case "winter": Text("Winter break", tableName: "BusCalendar")
                    case "term": Text("In term", tableName: "BusCalendar")
                    default: Text("Regular timetable preview. Holidays and extra trips may differ.", tableName: "BusCalendar")
                    }
                }
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
    }
}

struct ServerBusTripNotes: View {
    let info: ServerBusTripInfo
    let includeBoarding: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if info.extra {
                Label(info.title, systemImage: "plus.circle")
            } else if info.added {
                Label { Text("New departure", tableName: "BusCalendar") } icon: { Image(systemName: "plus.circle") }
            }
            if let via = info.via { Text(via) }
            if includeBoarding, let boarding = info.boarding { Text(boarding) }
        }
        .font(.caption)
    }
}

struct ServerBusRouteSection: View {
    let title: String
    let stops: [ServerBusStop]
    let trips: [ServerBusTrip]
    let model: ServerBusPlannerModel
    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            if trips.isEmpty { Text("No trips for this selection.").foregroundStyle(.secondary) }
            ForEach(trips) { trip in
                VStack(alignment: .leading, spacing: 8) {
                    if let info = trip.serviceInfo { ServerBusTripNotes(info: info, includeBoarding: false) }
                    ForEach(stops.sorted { $0.stopOrder < $1.stopOrder }, id: \.stopOrder) { stop in
                        let selected = stop.campus.id == model.origin || stop.campus.id == model.destination
                        HStack {
                            Text(campusName(stop.campus, locale: locale))
                            Spacer()
                            Text(stopClock(campusID: stop.campus.id, trip: trip)).monospacedDigit()
                        }
                        .font(selected ? .body : .caption)
                        .foregroundStyle(selected ? .primary : .secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text(title)
        } footer: {
            if !trips.isEmpty {
                Text("~ marks an estimate. Unknown times cannot identify a next departure.", tableName: "BusCalendar")
            }
        }
    }

    private func stopClock(campusID: Int, trip: ServerBusTrip) -> String {
        guard let clock = ServerBusStopClock.at(campusID: campusID, trip: trip) else { return "Unknown time".localized }
        return (clock.estimated ? "~" : "") + clock.text
    }
}
