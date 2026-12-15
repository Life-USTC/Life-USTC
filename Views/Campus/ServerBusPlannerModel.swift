import SwiftUI

struct ServerBusStopClock: Equatable {
    let minutes: Int
    let estimated: Bool
    var text: String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }

    /// The server permits estimates only between two known, same-day stop times.
    static func at(campusID: Int, trip: ServerBusTrip) -> Self? {
        let stops = trip.stopTimes.sorted { $0.stopOrder < $1.stopOrder }
        guard let index = stops.firstIndex(where: { $0.campusId == campusID }) else { return nil }
        if let minutes = stops[index].minutesSinceMidnight { return .init(minutes: minutes, estimated: false) }
        let before = stops[..<index].reversed().compactMap(\.minutesSinceMidnight).first
        let after = stops.dropFirst(index + 1).compactMap(\.minutesSinceMidnight).first
        guard let before, let after, before <= after else { return nil }
        return .init(minutes: (before + after + 1) / 2, estimated: true)
    }
}

@MainActor @Observable
final class ServerBusPlannerModel {
    struct PreferenceFailure {
        fileprivate enum Operation {
            case read
            case save(ServerBusPreference)
        }

        fileprivate let id = UUID()
        fileprivate let operation: Operation
        let message: String
    }

    private struct TimetableLoad {
        let id = UUID()
        let revision: UUID
        let versionKey: String?
    }

    private enum PreferenceState: Equatable {
        case unread, checking(ServerBusPreference), loaded
    }

    private let client: ServerClient
    private let defaults: UserDefaults
    static let recentRouteKey = "serverBusRecentRoute"
    private var timetableLoad: TimetableLoad?
    private var preferenceState = PreferenceState.unread
    private var preferencesLoaded: Bool { preferenceState == .loaded }
    private var selectionChanged = false
    @ObservationIgnored private var latestRefresh = UUID()
    @ObservationIgnored private var displayedRequest: DepartureRequest?
    // The automatic choice is nil even when the server identifies the current edition.
    private var loadedTimetable: (key: String?, value: ServerCampusBusTimetable)?
    private(set) var routeResult: ServerBusRouteSearchResponse?
    private(set) var next: ServerBusNextResponse?
    private(set) var isLoading = false
    private(set) var isLoadingDepartures = false
    private(set) var isSavingPreference = false
    private(set) var error: String?
    private(set) var departureError: String?
    private(set) var preferenceFailure: PreferenceFailure?
    private(set) var origin: Int?
    private(set) var destination: Int?
    private(set) var showDeparted = false
    var dayType = "auto"
    var versionKey: String? {
        didSet {
            guard versionKey != oldValue else { return }
            latestRefresh = UUID()
            isLoadingDepartures = false
            departureError = nil
            clearDepartures()
        }
    }

    init(client: ServerClient = .shared, defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
    }

    var timetable: ServerCampusBusTimetable? {
        loadedTimetable?.key == versionKey ? loadedTimetable?.value : nil
    }

    var availableVersions: [ServerCampusBusTimetable.Version]? {
        loadedTimetable?.value.availableVersions
    }

    var canSavePreference: Bool {
        timetable != nil && client.isAuthenticated && timetableLoad?.revision == client.sessionRevision
            && preferencesLoaded && selectionChanged && !isSavingPreference
    }

    struct DepartureRequest: Equatable {
        let revision: UUID
        let query: ServerBusNextQuery
    }

    func departureRequest(locale: String) -> DepartureRequest? {
        guard timetable != nil, let origin, let destination, origin != destination else { return nil }
        return DepartureRequest(revision: client.sessionRevision, query: .init(
            originCampusId: origin, destinationCampusId: destination, dayType: dayType,
            includeDeparted: showDeparted, versionKey: versionKey, locale: locale
        ))
    }

    var selectedDayType: ServerBusDayType {
        if let explicit = ServerBusDayType(rawValue: dayType) { return explicit }
        return ServerBusDayType(on: next?.atTime ?? Date())
    }

    private var selectedPreference: ServerBusPreference {
        .init(preferredOriginCampusId: origin, preferredDestinationCampusId: destination, showDepartedTrips: showDeparted)
    }

    func selectOrigin(_ id: Int?) { origin = id; editedSelection() }
    func selectDestination(_ id: Int?) { destination = id; editedSelection() }
    func setShowDeparted(_ value: Bool) { showDeparted = value; editedSelection(rememberRoute: false) }
    func reverse() { (origin, destination) = (destination, origin); editedSelection() }

    private func editedSelection(rememberRoute: Bool = true) {
        selectionChanged = true
        if case .checking = preferenceState { preferenceState = .unread }
        discardObsoleteRetry()
        if rememberRoute { saveRecentRoute() }
    }

    private func discardObsoleteRetry() {
        if case .save(let failed) = preferenceFailure?.operation, failed != selectedPreference {
            preferenceFailure = nil
        }
    }

    private func saveRecentRoute() {
        guard !client.isAuthenticated, let origin, let destination,
              let routes = timetable?.routes else { return }
        let route = ServerRecentBusRoute(origin: origin, destination: destination)
        guard route.isTraversable(in: routes), let data = try? JSONEncoder().encode(route) else { return }
        defaults.set(data, forKey: Self.recentRouteKey)
    }

    private func ownsSelection(_ load: TimetableLoad) -> Bool {
        timetableLoad?.id == load.id
            && load.revision == client.sessionRevision && load.versionKey == versionKey
    }

    private func isCurrent(_ load: TimetableLoad) -> Bool {
        !Task.isCancelled && ownsSelection(load)
    }

    func load() async {
        guard !Task.isCancelled else { return }
        let load = TimetableLoad(revision: client.sessionRevision, versionKey: versionKey)
        if timetableLoad?.revision != load.revision {
            origin = nil
            destination = nil
            showDeparted = false
            preferenceState = .unread
            selectionChanged = false
        }
        timetableLoad = load
        if !preferencesLoaded { preferenceFailure = nil }
        isLoading = true
        error = nil
        defer { if timetableLoad?.id == load.id { isLoading = false } }
        do {
            let value = try await client.fetchCampusBusTimetable(versionKey: load.versionKey)
            guard isCurrent(load) else { return }
            loadedTimetable = (load.versionKey, value)
            if !value.campuses.contains(where: { $0.id == origin }) { origin = value.routes.first?.stops.first?.campus.id }
            if !value.campuses.contains(where: { $0.id == destination }) { destination = value.routes.first?.stops.last?.campus.id }
            if !selectionChanged, !preferencesLoaded, let data = defaults.data(forKey: Self.recentRouteKey),
               let recent = try? JSONDecoder().decode(ServerRecentBusRoute.self, from: data),
               recent.isTraversable(in: value.routes) {
                origin = recent.origin
                destination = recent.destination
            }
            discardObsoleteRetry()
            // Saved stops can only be validated against a successfully loaded timetable.
            if !preferencesLoaded { await loadPreference() }
        } catch is CancellationError { return }
        catch {
            guard isCurrent(load) else { return }
            self.error = error.localizedDescription
        }
    }

    private func loadPreference() async {
        guard let load = timetableLoad, isCurrent(load), client.isAuthenticated, timetable != nil else { return }
        let retry = preferenceFailure
        preferenceFailure = nil
        defer {
            // An interrupted check must leave the original read available to its owner.
            if let retry, !preferencesLoaded, preferenceFailure == nil, ownsSelection(load) {
                preferenceFailure = retry
            }
        }
        do {
            let preference = try await client.fetchBusPreference(expectedRevision: load.revision)
            guard isCurrent(load) else { return }
            if !selectionChanged {
                if let id = preference.preferredOriginCampusId, timetable?.campuses.contains(where: { $0.id == id }) == true { origin = id }
                if let id = preference.preferredDestinationCampusId, timetable?.campuses.contains(where: { $0.id == id }) == true { destination = id }
                showDeparted = preference.showDepartedTrips
            } else if preferenceState == .checking(preference), preference == selectedPreference {
                selectionChanged = false
            }
            preferenceState = .loaded
        } catch is CancellationError { return }
        catch {
            guard isCurrent(load) else { return }
            preferenceFailure = .init(operation: .read, message: error.localizedDescription)
        }
    }

    func retryPreference(_ failure: PreferenceFailure) async {
        guard failure.id == preferenceFailure?.id else { return }
        switch failure.operation {
        case .read: await loadPreference()
        case .save(let submitted):
            guard submitted == selectedPreference else { return }
            await savePreference()
        }
    }

    func savePreference() async {
        guard canSavePreference, let revision = timetableLoad?.revision, !Task.isCancelled else { return }
        let preference = selectedPreference
        isSavingPreference = true
        preferenceFailure = nil
        defer { isSavingPreference = false }
        func isCurrent() -> Bool {
            revision == client.sessionRevision && !Task.isCancelled && preference == selectedPreference
        }
        func requestConfirmation() {
            preferenceState = .checking(preference)
            preferenceFailure = .init(
                operation: .read,
                message: "We couldn’t confirm the save. Retry checks your saved bus preferences.".localized
            )
        }
        do {
            let saved = try await client.saveBusPreference(preference, expectedRevision: revision)
            guard isCurrent() else { return }
            guard saved == preference else {
                requestConfirmation()
                return
            }
            selectionChanged = false
        } catch is CancellationError {
            return
        } catch ServerError.decodingError {
            guard isCurrent() else { return }
            requestConfirmation()
        } catch {
            guard isCurrent() else { return }
            preferenceFailure = .init(operation: .save(preference), message: error.localizedDescription)
        }
    }

    private func clearDepartures() {
        next = nil
        routeResult = nil
        displayedRequest = nil
    }

    func refreshDepartures(locale: String) async {
        let refresh = UUID()
        latestRefresh = refresh
        departureError = nil
        let request = departureRequest(locale: locale)
        // Keep the current timetable in place during its one-minute refresh.
        if request != displayedRequest { clearDepartures() }
        guard let request else {
            isLoadingDepartures = false
            return
        }
        isLoadingDepartures = next == nil
        defer { if latestRefresh == refresh { isLoadingDepartures = false } }

        func isCurrent() -> Bool {
            latestRefresh == refresh && !Task.isCancelled && request == departureRequest(locale: locale)
        }
        do {
            let query = request.query
            async let routes = client.searchBusRoutes(origin: query.originCampusId, destination: query.destinationCampusId,
                                                      versionKey: query.versionKey, locale: query.locale)
            async let departures = client.fetchNextBuses(query)
            let response = try await (routes, departures)
            guard isCurrent() else { return }
            routeResult = response.0
            next = response.1
            displayedRequest = request
        } catch is CancellationError { return }
        catch {
            guard isCurrent() else { return }
            next = nil
            departureError = error.localizedDescription
        }
    }

    func trips(for routeID: Int) -> [ServerBusTrip] {
        guard let origin else { return [] }
        let now = referenceMinutes
        return (timetable?.trips ?? []).filter {
            guard $0.routeId == routeID, $0.dayType == selectedDayType else { return false }
            guard !showDeparted, let clock = ServerBusStopClock.at(campusID: origin, trip: $0) else { return true }
            return clock.minutes >= now
        }.sorted {
            let left = ServerBusStopClock.at(campusID: origin, trip: $0)?.minutes ?? Int.max
            let right = ServerBusStopClock.at(campusID: origin, trip: $1)?.minutes ?? Int.max
            return left == right ? $0.position < $1.position : left < right
        }
    }

    var orderedRoutes: [ServerBusRouteSearchResponse.Route] {
        (routeResult?.routes ?? []).sorted {
            let left = nextBoardingMinutes(routeID: $0.id)
            let right = nextBoardingMinutes(routeID: $1.id)
            return left == right ? $0.id < $1.id : left < right
        }
    }

    private var referenceMinutes: Int {
        let calendar = ProductCalendar.calendar
        let date = next?.atTime ?? Date()
        return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    private func nextBoardingMinutes(routeID: Int) -> Int {
        guard let origin else { return Int.max }
        return trips(for: routeID).compactMap { ServerBusStopClock.at(campusID: origin, trip: $0)?.minutes }
            .filter { $0 >= referenceMinutes }.min() ?? Int.max
    }
}
