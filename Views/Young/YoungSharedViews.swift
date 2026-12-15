//
//  YoungSharedViews.swift
//  Life@USTC
//
//  Shared views and formatting for the Second Classroom feature.
//

import Foundation
import SwiftUI

struct YoungEventsLoadingStatus: View {
    let model: YoungEventsPageModel

    var body: some View {
        if !model.events.isEmpty {
            if model.isLoading {
                ProgressView("Loading more activities…")
                    .accessibilityIdentifier("young.loadingMore")
            } else if let error = model.error {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Some activities have not loaded yet.")
                    Text(error).font(.caption).foregroundStyle(.secondary)
                    Button("Continue loading") { Task { await model.continueLoading() } }
                        .accessibilityIdentifier("young.continueLoading")
                }
            }
        }
    }
}

struct YoungErrorView: View {
    let error: String
    let retry: () -> Void
    let reauthorize: Bool

    init(error: String, retry: @escaping () -> Void, reauthorize: Bool = false) {
        self.error = error
        self.retry = retry
        self.reauthorize = reauthorize
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.title)
                .foregroundStyle(.orange)
            Text("Unable to load")
                .font(.headline)
            Text(error)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Retry", action: retry)
                .buttonStyle(.borderedProminent)
            if reauthorize {
                YoungReauthorizeButton()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .padding()
    }
}

struct YoungReauthorizeButton: View {
    @Bindable private var account = ServerAccountStore.shared
    @State private var isLoading = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 6) {
            Button("Sign in again to authorize") {
                Task {
                    isLoading = true
                    error = nil
                    account.logout()
                    do {
                        await account.login()
                        if let accountError = account.error {
                            throw ServerError.serverError(accountError)
                        }
                    } catch {
                        self.error = error.localizedDescription
                    }
                    isLoading = false
                }
            }
            .disabled(isLoading)
            if isLoading { ProgressView() }
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }
}

struct YoungLoginRequiredView: View {
    @Bindable private var account = ServerAccountStore.shared
    @State private var isLoading = false
    @State private var error: String?

    var body: some View {
        // A list row can grow with its content. A standalone calendar or
        // activity page may need to scroll to reach Sign In at large sizes.
        ViewThatFits(in: .vertical) {
            prompt.fixedSize(horizontal: false, vertical: true)
            ScrollView { prompt }
        }
    }

    private var prompt: some View {
        VStack(spacing: 14) {
            Image(systemName: AccountSymbol.signIn)
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Sign in to use workspace features")
                .font(.headline)
                .multilineTextAlignment(.center)
            Button {
                Task {
                    isLoading = true
                    error = nil
                    do {
                        await account.login()
                        if let accountError = account.error {
                            throw ServerError.serverError(accountError)
                        }
                    } catch {
                        self.error = error.localizedDescription
                    }
                    isLoading = false
                }
            } label: {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Text("Sign In")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isLoading)
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 280)
    }
}

enum YoungFormatting {
    static func notificationDescription(_ notification: ServerYoungNotification, locale: Locale = .current) -> String {
        if notification.kind == "organizer_digest" {
            if notification.youngId != nil, !notification.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return localizedFormat("New activity from %@", notification.body)
            }
            guard let prefix = notification.body.range(of: #"^\d+ 个新活动 / new events: "#, options: .regularExpression),
                  let count = Int(notification.body[..<prefix.upperBound].prefix(while: \.isNumber)) else {
                return notification.body
            }
            let key = count == 1 ? "%d new activity: " : "%d new activities: "
            return localizedFormat(key, count) + notification.body[prefix.upperBound...]
        }
        if notification.kind == "event_changed" {
            if notification.body == "来源暂缺，请核实校方信息 / Source unavailable; check the official event page." {
                return "The source is currently unavailable. Check the official event page before attending or registering.".localized
            }
            let paragraphs = notification.body.components(separatedBy: "\n\n")
            if paragraphs.count == 2, paragraphs.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                return paragraphs[locale.language.languageCode?.identifier == "zh" ? 0 : 1]
            }
        }
        let key: String
        switch notification.kind {
        case "signup_open": key = "Registration is now open. Visit the official event page to register."
        case "signup_deadline": key = "Registration closes within 24 hours. Check the deadline before signing up."
        case "event_start": key = "This activity starts within an hour. Check the time and venue."
        case "event_changed": key = "Activity details or source availability changed. Check the latest time, venue and registration status."
        default: key = "Reminders from your favorite activities and organizers."
        }
        return key.localized
    }

    static func calendarEvents(
        _ events: [ServerYoungEvent], on date: Date, mode: YoungCalendarDisplayMode, basis: YoungEventTimeBasis
    ) -> [ServerYoungEvent] {
        let day = YoungCalendarDate.dayStart(date)
        let next = YoungCalendarDate.calendar.date(byAdding: .day, value: 1, to: day)!
        return events.filter { event in
            let times = event.dateRange(for: basis)
            guard let start = times.0 else { return false }
            let startsToday = start >= day && start < next
            if mode != .day { return startsToday }
            guard let end = times.1 else { return startsToday }
            return start < next && (end > day || (start == end && start == day))
        }.sorted { left, right in
            let lhs = left.dateRange(for: basis).0!
            let rhs = right.dateRange(for: basis).0!
            if (lhs >= day) != (rhs >= day) { return lhs >= day }
            return lhs == rhs ? left.youngId < right.youngId : lhs < rhs
        }
    }

    static func calendarConflicts(
        events: [ServerYoungEvent], personal: [ServerPersonalCalendarEvent]
    ) -> Set<String> {
        let occupied = personal.filter {
            ["schedule", "exam", "young_event"].contains($0.type) && $0.hasTime != false
        }.flatMap { item in
            (item.conflictIntervals ?? []).filter { $0.endAt > $0.startAt }
                .map { (youngId: item.youngId, interval: $0) }
        }
        return Set(events.filter { event in
            (event.conflictIntervals ?? []).contains { interval in
                guard interval.endAt > interval.startAt else { return false }
                return occupied.contains { item in
                    item.youngId != event.youngId && interval.startAt < item.interval.endAt
                        && interval.endAt > item.interval.startAt
                }
            }
        }.map(\.youngId))
    }

    static func localizedFormat(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: key.localized, arguments: arguments)
    }

    static func dateRange(_ start: Date?, _ end: Date?, locale: Locale = .current) -> String {
        let time = Date.FormatStyle(
            time: .shortened, locale: locale, calendar: YoungCalendarDate.calendar, timeZone: YoungCalendarDate.shanghai
        )
        let full = time.month(.abbreviated).day().year()
        switch (start, end) {
        case let (start?, end?):
            let sameDay = YoungCalendarDate.calendar.isDate(start, inSameDayAs: end)
            return "\(start.formatted(full)) – \(end.formatted(sameDay ? time : full))"
        case let (start?, nil):
            return start.formatted(full)
        case let (nil, end?):
            return localizedFormat("Ends %@", end.formatted(full))
        case (nil, nil):
            return "Time unavailable".localized
        }
    }

    static func dayTitle(_ date: Date, locale: Locale = .current) -> String {
        let style = Date.FormatStyle(
            locale: locale, calendar: YoungCalendarDate.calendar, timeZone: YoungCalendarDate.shanghai
        )
        return date.formatted(style.month(.abbreviated).day().weekday(.wide))
    }

    static func countText(_ count: Int, key: String) -> String {
        localizedFormat(key, count)
    }
}

struct YoungSourceFreshnessView: View {
    let source: ServerYoungCatalogSource
    @Environment(\.locale) private var locale

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                if source.status == "stale" {
                    Text("Activity details may be out of date.")
                } else if source.status != "fresh", source.lastSyncedAt != nil {
                    Text("Catalog status unknown")
                }
                if let synced = source.lastSyncedAt {
                    let time = YoungFormatting.dateRange(synced, nil, locale: locale)
                    Text("Last synced \(time) (Shanghai)")
                } else {
                    Text("Last sync time unavailable")
                }
            }
        } icon: {
            Image(systemName: source.status == "stale" ? "clock.badge.exclamationmark" : "clock")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

struct YoungEventRow: View {
    let event: ServerYoungEvent
    let basis: YoungEventTimeBasis
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(event.name)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            if let organizer = event.primaryOrganizerName, !organizer.isEmpty {
                Text(organizer)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            let range = event.dateRange(for: basis)
            Text(YoungFormatting.dateRange(range.0, range.1, locale: locale))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TimelineView(.explicit(YoungEventStatus.transitions(for: event))) { context in
                Text(YoungEventStatus(event, now: context.date).summary)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("young.status.\(event.youngId)")
            }

            let module = YoungModule.title(event.module, code: event.moduleCode)
            let facts = [event.category, module, event.activityLevel]
                .compactMap { $0 }.filter { !$0.isEmpty }
            if !facts.isEmpty {
                Text(facts.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("young.facts.\(event.youngId)")
            }
            if let location = event.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct YoungCalendarDayAgenda: View {
    let date: Date
    let events: [ServerYoungEvent]
    let basis: YoungEventTimeBasis
    var conflictingEventIDs: Set<String> = []
    var showsEmptyMessage = true

    var body: some View {
        Section {
            if events.isEmpty && showsEmptyMessage {
                Text("No activities")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(events) { event in
                    NavigationLink {
                        YoungEventDetailView(youngId: event.youngId)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            YoungEventRow(event: event, basis: basis)
                            if conflictingEventIDs.contains(event.youngId) {
                                Label("Calendar conflict", systemImage: "calendar.badge.exclamationmark")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                    .accessibilityIdentifier("young.conflict.\(event.youngId)")
                            }
                        }
                    }
                }
            }
        } header: {
            Text(YoungFormatting.dayTitle(date))
        }
    }
}

extension ServerYoungEvent {
    func overlaps(day date: Date, basis: YoungEventTimeBasis) -> Bool {
        let calendar = YoungCalendarDate.calendar
        let dayStart = YoungCalendarDate.dayStart(date)
        let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        let range = dateRange(for: basis)
        guard let first = range.0 ?? range.1 else { return false }
        let start = range.0 ?? first
        let end = range.1 ?? first.addingTimeInterval(1)
        // Treat the end as exclusive. An event ending at midnight is shown on
        // the preceding day and does not leak into the following day's agenda.
        return start < nextDayStart && end > dayStart
    }
}
