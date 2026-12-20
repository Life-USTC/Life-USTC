import SwiftUI

/// A request has its own state. Changing the date or version discards the old
/// result before the next fetch, even if the previous response arrives late.
private struct CalendarContent<Content: View>: View {
    let model: ServerBusPlannerModel
    let day: Date?
    @ViewBuilder let content: (ServerBusCalendar) -> Content

    var body: some View {
        let request = Request(day: day.map(ServerBusCalendar.day), version: model.versionKey, fetchedAt: model.timetable?.fetchedAt)
        DayResult(model: model, day: day ?? model.now, request: request, content: content).id(request)
    }

    private struct Request: Hashable {
        let day: String?
        let version: String?
        let fetchedAt: Date?
    }

    private struct DayResult: View {
        let model: ServerBusPlannerModel
        let day: Date
        let request: Request
        let content: (ServerBusCalendar) -> Content
        @State private var result: Result<ServerCampusBusTimetable, Error>?

        var body: some View {
            switch result {
            case .success(let timetable):
                content(ServerBusCalendar(timetable: timetable, date: day))
            case .failure(let error):
                ListLoadErrorRow(message: error.localizedDescription) { result = nil }
            case nil:
                ProgressView("Loading bus timetable…").task {
                    do {
                        let value = try await model.fetchDay(request.day, versionKey: request.version)
                        guard !Task.isCancelled else { return }
                        result = .success(value)
                    } catch {
                        guard !Task.isCancelled else { return }
                        result = .failure(error)
                    }
                }
            }
        }
    }
}

struct ServerBusRecurringPreview: View {
    let model: ServerBusPlannerModel

    var body: some View {
        CalendarContent(model: model, day: nil) { calendar in
            Section {
                Text("Regular timetable preview. Holidays and extra trips may differ.", tableName: "BusCalendar")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.orderedRoutes) { route in
                ServerBusRouteSection(title: route.descriptionPrimary, stops: route.stops,
                                      trips: model.trips(for: route.id, preview: calendar.timetable), model: model)
            }
        }
    }
}

struct ServerBusCalendarSections: View {
    let model: ServerBusPlannerModel

    var body: some View {
        if let origin = model.origin, let destination = model.destination, origin != destination {
            CalendarContent(model: model, day: model.travelDate ?? model.now) { calendar in
                let routes = calendar.routes(from: origin, to: destination)
                let service = calendar.timetable.service
                let suspended = service?.isSuspended(routes: routes) == true
                Section {
                    if let service {
                        ServerBusServiceLabel(service: service)
                    } else {
                        Text("Regular timetable preview. Holidays and extra trips may differ.", tableName: "BusCalendar")
                    }
                    if suspended && service?.status != "suspended" {
                        Text("This route is suspended on this date.", tableName: "BusCalendar")
                    } else if routes.isEmpty && service?.status == "scheduled" {
                        Text("No trips for this selection.").foregroundStyle(.secondary)
                    }
                    let tables = calendar.tables(for: routes)
                    ForEach(tables.indices, id: \.self) { index in
                        let table = tables[index]
                        VStack(alignment: .leading, spacing: 4) {
                            if table.pattern != "off", let boarding = table.boarding { Text(boarding) }
                            if let url = URL(string: table.url) {
                                Link(table.title, destination: url)
                            }
                            if let until = table.until {
                                Text(verbatim: "\(table.from) – \(until)").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption)
                    }
                } header: {
                    Text(verbatim: ServerBusCalendar.day(calendar.date))
                }
                if !suspended && service?.status != "unpublished" {
                    ForEach(routes) { route in
                        let trips = calendar.trips(on: route.id, boardingAt: origin, showDeparted: model.showDeparted, now: model.now)
                        ServerBusRouteSection(title: route.descriptionPrimary ?? route.nameCn ?? "",
                                              stops: route.stops, trips: trips, model: model)
                    }
                }
            }
        }
    }
}

struct ServerBusCalendarMap: View {
    let model: ServerBusPlannerModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            CalendarContent(model: model, day: timeline.date) { calendar in
                let timetable = calendar.mapTimetable
                if timetable.trips.isEmpty {
                    if let service = timetable.service, service.status != "scheduled" {
                        ServerBusServiceLabel(service: service).padding()
                    } else {
                        Text("No trips for this selection.")
                    }
                } else {
                    ServerBusMapView(timetable: timetable)
                        .safeAreaInset(edge: .top) {
                            if calendar.isPreview {
                                Text("Regular timetable preview. Holidays and extra trips may differ.", tableName: "BusCalendar")
                                    .font(.caption).padding().background(.regularMaterial)
                            } else {
                                Text("Today's routes (Shanghai)", tableName: "BusCalendar")
                                    .font(.caption).padding(8).background(.regularMaterial, in: Capsule())
                            }
                        }
                }
            }
        }
    }
}
