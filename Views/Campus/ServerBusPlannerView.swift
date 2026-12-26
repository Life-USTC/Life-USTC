import MapKit
import SwiftUI

struct ServerBusPlannerView: View {
    @Environment(\.locale) private var locale
    @Bindable private var account = ServerAccountStore.shared
    @State private var model = ServerBusPlannerModel()

    var body: some View {
        List {
            if let error = model.error { Section { ListLoadErrorRow(message: error) { await model.load() } } }
            if model.isLoading && model.timetable == nil { ProgressView("Loading bus timetable…") }
            if let timetable = model.timetable {
                Section {
                    if model.isLoadingDepartures { ProgressView() }
                    if let next = model.next { departureRows(next) }
                    if let error = model.departureError {
                        ListLoadErrorRow(message: error) { await model.refreshDepartures(locale: campusAPILocale(locale)) }
                    }
                    if model.origin == model.destination { Text("Choose different departure and arrival campuses.").foregroundStyle(.secondary) }
                } header: {
                    if model.dayType != "auto" {
                        Text("Regular service preview", tableName: "BusCalendar")
                    } else if ServerBusCalendar.startTime(for: model.travelDate) != nil {
                        Text("First available departure", tableName: "BusCalendar")
                    } else {
                        Text("Next Departure")
                    }
                } footer: {
                    if model.dayType == "auto", ServerBusCalendar.startTime(for: model.travelDate) == nil,
                       let updated = model.next?.atTime {
                        Text(String(format: "Updated at %@ (Shanghai)".localized, campusClock(updated, locale: locale)))
                    }
                }
                Section("Route") {
                    Picker("From", selection: Binding(get: { model.origin }, set: { model.selectOrigin($0) })) {
                        Text("Select campus").tag(nil as Int?)
                        ForEach(timetable.campuses) { campus in Text(campusName(campus, locale: locale)).tag(Optional(campus.id)) }
                    }
                    .accessibilityIdentifier("bus_origin")
                    Picker("To", selection: Binding(get: { model.destination }, set: { model.selectDestination($0) })) {
                        Text("Select campus").tag(nil as Int?)
                        ForEach(timetable.campuses) { campus in Text(campusName(campus, locale: locale)).tag(Optional(campus.id)) }
                    }
                    .accessibilityIdentifier("bus_destination")
                    Button { model.reverse() } label: { Label("Reverse Direction", systemImage: "arrow.up.arrow.down") }
                        .accessibilityIdentifier("bus_reverse")
                    Picker("Day", selection: $model.dayType) {
                        ForEach(["auto", "weekday", "saturday", "sunday"], id: \.self) { day in Text(dayTitle(day)).tag(day) }
                    }
                    if model.dayType == "auto" {
                        ServerBusTravelDatePicker(model: model)
                    }
                    Toggle("Show Departed Trips", isOn: Binding(get: { model.showDeparted }, set: { model.setShowDeparted($0) }))
                    if account.isAuthenticated {
                        Button("Save Bus Preferences") { Task { await model.savePreference() } }
                            .disabled(!model.canSavePreference)
                            .accessibilityIdentifier("bus_save_preferences")
                        if model.isSavingPreference { ProgressView() }
                        if let error = model.preferenceError {
                            ListLoadErrorRow(message: error) {
                                if model.canSavePreference { await model.savePreference() }
                                else { await model.loadPreference() }
                            }
                        }
                    }
                    NavigationLink { ServerBusCalendarMap(model: model) } label: { Label("Shuttle Map", systemImage: "map") }
                }
                .disabled(model.isSavingPreference)
                Section {
                    Picker("Timetable Version", selection: $model.versionKey) {
                        Text("Current timetable").tag(nil as String?)
                        ForEach(timetable.availableVersions) { version in
                            Text(versionLabel(version)).tag(Optional(version.key))
                        }
                    }
                    if let notice = timetable.notice {
                        if let message = notice.message { Text(message).font(.caption) }
                        if let rawURL = notice.url, let url = URL(string: rawURL) { Link("Timetable Notice", destination: url) }
                    }
                }
                if !model.isLoading {
                    if model.dayType == "auto" {
                        ServerBusCalendarSections(model: model)
                    } else {
                        ServerBusRecurringPreview(model: model)
                    }
                }
            }
        }
        .navigationTitle("Bus Timetable")
        .accountToolbar()
        .task(id: "\(account.sessionRevision):\(model.versionKey ?? "current")") { await model.load() }
        .task(id: model.departureRequest(locale: campusAPILocale(locale))) {
            while !Task.isCancelled {
                await model.refreshDepartures(locale: campusAPILocale(locale))
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
        .refreshable {
            await model.load()
            await model.refreshDepartures(locale: campusAPILocale(locale))
        }
    }

    @ViewBuilder
    private func departureRows(_ response: ServerBusNextResponse) -> some View {
        let options = response.boardingOptions
        if model.dayType == "auto", let service = response.service {
            ServerBusServiceLabel(service: service)
        }
        if let first = options.first {
            VStack(alignment: .leading, spacing: 6) {
                if let date = first.serviceDayTitle(locale: locale) {
                    Label(date, systemImage: "calendar").font(.subheadline.weight(.medium))
                } else if first.id == response.nextAvailableDeparture?.id {
                    Text(String(format: "Next available service · %@".localized, dayTitle(first.dayType.rawValue)))
                        .font(.subheadline.weight(.medium))
                }
                clocks(first, prominent: true)
                routeDescription(first)
                if let info = first.serviceInfo { ServerBusTripNotes(info: info, includeBoarding: true) }
            }
            .accessibilityElement(children: .combine)
            ForEach(Array(options.dropFirst())) { trip in
                VStack(alignment: .leading, spacing: 4) {
                    clocks(trip, prominent: false)
                    if let info = trip.serviceInfo { ServerBusTripNotes(info: info, includeBoarding: info.boarding != first.serviceInfo?.boarding) }
                    if trip.routeId == first.routeId {
                        Text("Also on this route").font(.caption).foregroundStyle(.secondary)
                    } else {
                        routeDescription(trip)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } else if response.service?.status != "unpublished" && response.service?.status != "suspended" {
            Text(response.message ?? "No upcoming departures".localized).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func routeDescription(_ trip: ServerBusDeparture) -> some View {
        if let origin = trip.originCampus, let destination = trip.destinationCampus {
            Text("\(campusName(origin, locale: locale)) → \(campusName(destination, locale: locale))")
        }
        Text(trip.route.descriptionPrimary).font(.caption).foregroundStyle(.secondary)
    }

    private func clocks(_ trip: ServerBusDeparture, prominent: Bool) -> some View {
        let departure = Text(trip.departureClock)
            .font(prominent ? .largeTitle.bold() : .headline)
            .foregroundStyle(prominent ? Color.accentColor : Color.primary)
            .accessibilityLabel(Text(String(format: "Departs %@".localized, trip.departureClock)))
        let arrival = trip.arrivalClock
        let arrivalLabel = String(format: "Arrives %@".localized, arrival)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                departure
                Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(arrival).font(prominent ? .title2 : .body)
                    .accessibilityLabel(Text(arrivalLabel))
            }
            .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 2) {
                departure
                Text(arrivalLabel)
            }
        }
        .monospacedDigit()
    }

    private func dayTitle(_ day: String) -> String {
        switch day {
        case "weekday": "Weekday".localized
        case "saturday": "Saturday".localized
        case "sunday": "Sunday".localized
        default: String(localized: "By date", table: "BusCalendar")
        }
    }

    private func versionLabel(_ version: ServerCampusBusTimetable.Version) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = ProductCalendar.timeZone
        formatter.dateStyle = .medium
        let date = formatter.string(from: version.effectiveFrom ?? version.importedAt)
        return String(format: "Timetable from %@".localized, date)
    }
}

struct ServerBusMapView: View {
    let timetable: ServerCampusBusTimetable
    @Environment(\.locale) private var locale

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let trips = ServerBusActiveTrip.trips(timetable.trips, at: timeline.date)
            Map {
                ForEach(timetable.routes) { route in
                    MapPolyline(coordinates: route.stops.sorted { $0.stopOrder < $1.stopOrder }.map {
                        CLLocationCoordinate2D(latitude: $0.campus.latitude, longitude: $0.campus.longitude)
                    })
                    .stroke(Color.accentColor, lineWidth: 3)
                }
                ForEach(timetable.campuses) { campus in
                    Marker(campusName(campus, locale: locale), coordinate: CLLocationCoordinate2D(latitude: campus.latitude, longitude: campus.longitude))
                }
                ForEach(trips) { trip in
                    if let route = timetable.routes.first(where: { $0.id == trip.routeID }),
                       let coordinate = trip.coordinate(in: route) {
                        Annotation(trip.status == .enRoute ? "Estimated bus location".localized : "Departing within 60 minutes".localized,
                                   coordinate: coordinate) {
                            Image(systemName: "bus.fill")
                                .padding(8)
                                .foregroundStyle(.white)
                                .background(trip.status == .enRoute ? Color.accentColor : .orange, in: Circle())
                                .symbolEffect(.pulse, options: .repeating)
                        }
                    }
                }
            }
            .mapControls { MapCompass(); MapScaleView() }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bus positions are timetable estimates, not GPS locations.").font(.caption)
                    Text(String(format: "Updated at %@ (Shanghai)".localized, campusClock(timeline.date, locale: locale)))
                        .font(.caption).foregroundStyle(Color.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.regularMaterial)
            }
            .navigationTitle("Shuttle Map")
            .accountToolbar()
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
