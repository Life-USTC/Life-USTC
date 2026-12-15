//
//  YoungDetailViews.swift
//  Life@USTC
//
//  Public Second Classroom activity and organizer details.
//

import Foundation
import SwiftUI

struct YoungEventDetailView: View {
    let youngId: String

    @Environment(\.locale) private var locale
    @State private var event: ServerYoungEvent?
    @State private var isLoading = false
    @State private var error: String?

    var body: some View {
        Group {
            if let error, event == nil && !isLoading {
                YoungErrorView(error: error) { Task { await load() } }
            } else if let event {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            if let imageURL = event.imageUrl, let url = URL(string: imageURL, relativeTo: ServerClient.shared.baseURL)?.absoluteURL {
                                AsyncImage(url: url) { image in
                                    image.resizable().scaledToFit()
                                } placeholder: {
                                    Rectangle().fill(.quaternary)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 150)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            Text(event.name)
                                .font(.title2.bold())
                            if let category = event.category, !category.isEmpty {
                                Text(category)
                                    .foregroundStyle(.secondary)
                            }
                            if event.sourceMissing == true {
                                Label(
                                    "The source no longer lists this activity; retained for discussion and history.",
                                    systemImage: "clock.badge.exclamationmark"
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            } else if let lastSeenAt = event.lastSeenAt {
                                let time = YoungFormatting.dateRange(lastSeenAt, nil, locale: locale)
                                Label("Last listed \(time) (Shanghai)", systemImage: "clock")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 4)

                        detailFields(event)
                    }

                    if let unit = event.organizingUnit {
                        Section("Organizing unit") {
                            organizationLink(unit, role: "unit")
                        }
                    } else if let organizerId = event.organizerId, let organizer = event.organizer {
                        Section("Organizer") {
                            NavigationLink {
                                YoungOrganizerDetailView(organizerId: organizerId)
                            } label: {
                                Label(organizer, systemImage: "person.2")
                            }
                        }
                    }
                    if let sponsors = event.sponsors, !sponsors.isEmpty {
                        Section("Sponsoring organizations") {
                            ForEach(sponsors) { organizationLink($0, role: "sponsor") }
                        }
                    }
                    if let organizers = event.organizers, !organizers.isEmpty {
                        Section("Delivery organizations") {
                            ForEach(organizers) { organizationLink($0, role: "organizer") }
                        }
                    }
                    if let series = event.seriesParent {
                        Section("Activity series") {
                            seriesActivityLink(series)
                        }
                    }
                    if let sessions = event.seriesSessions, !sessions.isEmpty {
                        Section("Series sessions") {
                            ForEach(sessions) { seriesActivityLink($0) }
                        }
                    }

                    Section("Registration") {
                        TimelineView(.explicit(YoungEventStatus.transitions(for: event))) { context in
                            let status = YoungEventStatus(event, now: context.date)
                            VStack(alignment: .leading, spacing: 10) {
                                Text((status.registration ?? .unconfirmed).rawValue.localized)
                                    .font(.subheadline)
                                if let url = event.officialWebsiteURL {
                                    Link(destination: url) {
                                        Label("Open Young website", systemImage: "arrow.up.right.square")
                                            .frame(maxWidth: .infinity, minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.bordered)
                                    .accessibilityIdentifier("young.signup")
                                }
                            }
                        }
                    }

                    Section("Favorites and reminders") {
                        YoungEventSubscriptionPanel(youngId: event.youngId)
                    }

                    if event.description != nil || event.participationNotes != nil {
                        Section("Activity description") {
                            DisclosureGroup("Read description and participation notes") {
                                if let html = event.description, !html.isEmpty {
                                    ServerRenderedContent(html: html)
                                }
                                if let html = event.participationNotes, !html.isEmpty {
                                    ServerRenderedContent(html: html)
                                }
                            }
                        }
                    }

                    Section("Comments") {
                        CommentListView(
                            viewModel: CommentListViewModel(
                                targetType: "young-event",
                                youngId: event.youngId
                            )
                        )
                        .frame(minHeight: 260)
                    }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Activity")
        .accountToolbar()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ServerContentShareButton(route: .youngEvent(youngId)) }
        .task(id: youngId) { await load() }
    }

    @ViewBuilder
    private func detailFields(_ event: ServerYoungEvent) -> some View {
        let activityRange = event.dateRange(for: .activity)
        if activityRange.0 != nil || activityRange.1 != nil {
            LabeledContent("Activity time", value: YoungFormatting.dateRange(activityRange.0, activityRange.1, locale: locale))
        }
        let registrationRange = event.dateRange(for: .registration)
        if registrationRange.0 != nil || registrationRange.1 != nil {
            LabeledContent("Signup window", value: YoungFormatting.dateRange(registrationRange.0, registrationRange.1, locale: locale))
        }
        if let location = event.location, !location.isEmpty {
            LabeledContent("Location", value: location)
        }
        if event.organizingUnit == nil, let department = event.department, !department.isEmpty {
            LabeledContent("Department", value: department)
        }
        if let hours = event.hours {
            LabeledContent("Hours", value: String(format: "%.1f", hours))
        }
        if let capacity = event.capacity { LabeledContent("Capacity", value: String(capacity)) }
        if let module = YoungModule.title(event.module, code: event.moduleCode) {
            LabeledContent("Module", value: module)
        }
        TimelineView(.explicit(YoungEventStatus.transitions(for: event))) { context in
            let status = YoungEventStatus(event, now: context.date)
            VStack(spacing: 8) {
                if let phase = status.activity {
                    LabeledContent("Activity status", value: phase.rawValue.localized)
                }
                if let source = status.publication {
                    LabeledContent("Source status", value: source)
                }
            }
        }
    }

    private func organizationLink(_ organization: ServerYoungOrganizationReference, role: String) -> some View {
        NavigationLink {
            YoungOrganizerDetailView(organizerId: organization.organizerId)
        } label: {
            Label(
                organization.name ?? YoungFormatting.localizedFormat("Organization name pending (%@)", organization.sourceId),
                systemImage: "person.2"
            )
        }
        .accessibilityIdentifier("young.organization.\(role).\(organization.sourceId)")
    }

    private func seriesActivityLink(_ activity: ServerYoungSeriesActivity) -> some View {
        NavigationLink {
            YoungEventDetailView(youngId: activity.youngId)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(activity.name)
                if activity.startAt != nil || activity.endAt != nil {
                    Text(YoungFormatting.dateRange(activity.startAt, activity.endAt, locale: locale))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let location = activity.location, !location.isEmpty {
                    Text(location)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("young.series.\(activity.youngId)")
    }

    private func load() async {
        isLoading = true
        error = nil
        event = nil
        do {
            event = try await ServerClient.shared.fetchYoungEvent(youngId: youngId)
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }
}

@Observable
private final class YoungOrganizerDetailModel {
    var organizer: ServerYoungOrganizer?
    var events: [ServerYoungEvent] = []
    var unknownDateCount = 0
    var source: ServerYoungCatalogSource?
    var isLoading = false
    var error: String?

    private var generation = 0

    func load(id: String) async {
        generation += 1
        let requestGeneration = generation
        if organizer?.id != id {
            organizer = nil
            events = []
            unknownDateCount = 0
            source = nil
        }
        isLoading = true
        error = nil
        defer { if requestGeneration == generation { isLoading = false } }
        do {
            let organizer = try await ServerClient.shared.fetchYoungOrganizer(organizerId: id)
            guard requestGeneration == generation, !Task.isCancelled else { return }
            self.organizer = organizer
            let page = try await ServerClient.shared.fetchYoungEventsPage(.init(organizerID: organizer.id))
            guard requestGeneration == generation, !Task.isCancelled else { return }
            events = page.data
            unknownDateCount = page.unknownDateCount
            source = page.source
        } catch {
            guard requestGeneration == generation, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}

struct YoungOrganizerDetailView: View {
    let organizerId: String
    @State private var model = YoungOrganizerDetailModel()

    var body: some View {
        Group {
            if let error = model.error, model.organizer == nil && !model.isLoading {
                YoungErrorView(error: error) { Task { await model.load(id: organizerId) } }
            } else if let organizer = model.organizer {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(organizer.name)
                                .font(.title2.bold())
                            if organizer.normalizedName != organizer.name {
                                Text(organizer.normalizedName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 14) {
                                if let count = organizer.totalCount {
                                    Text(YoungFormatting.countText(count, key: "%d total"))
                                }
                                if let count = organizer.activeCount {
                                    Text(YoungFormatting.countText(count, key: "%d in source signup list"))
                                }
                                if let count = organizer.upcomingCount {
                                    Text(YoungFormatting.countText(count, key: "%d upcoming"))
                                }
                                if let count = organizer.historyCount {
                                    Text(YoungFormatting.countText(count, key: "%d past"))
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            if let source = model.source {
                                YoungSourceFreshnessView(source: source)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    YoungOrganizerFollowPanel(organizerId: organizer.id)

                    if let error = model.error {
                        Section {
                            Text(error).foregroundStyle(.secondary)
                            Button("Retry activity list") { Task { await model.load(id: organizerId) } }
                        }
                    }

                    if model.unknownDateCount > 0 {
                        Section {
                            NavigationLink {
                                YoungEventsListView(
                                    dateUnknown: true,
                                    filters: .init(organizerId: organizer.id)
                                )
                            } label: {
                                Label(
                                    YoungFormatting.countText(
                                        model.unknownDateCount,
                                        key: "%d activities have unknown dates"
                                    ),
                                    systemImage: "questionmark.circle"
                                )
                            }
                        } footer: {
                            Text("Activities with no date for the selected time basis.")
                        }
                    }

                    eventSection("In source signup list", events: model.events.filter(\.isActive))
                    eventSection(
                        "Upcoming activities",
                        events: model.events.filter {
                            !$0.isActive && $0.startAt != nil && ($0.startAt ?? .distantPast) >= Date()
                        }
                    )
                    eventSection(
                        "Past activities",
                        events: model.events.filter {
                            !$0.isActive && $0.startAt != nil && ($0.startAt ?? .distantFuture) < Date()
                        }
                    )
                    eventSection(
                        "Date unavailable",
                        events: model.events.filter { !$0.isActive && $0.startAt == nil }
                    )
                }
                .overlay {
                    if model.isLoading { ProgressView() }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(Text(model.organizer?.name ?? "Organizer".localized))
        .accountToolbar()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ServerContentShareButton(route: .organizer(model.organizer?.id ?? organizerId)) }
        .task(id: organizerId) { await model.load(id: organizerId) }
        .refreshable { await model.load(id: organizerId) }
    }

    @ViewBuilder
    private func eventSection(_ title: String, events: [ServerYoungEvent]) -> some View {
        if !events.isEmpty {
            Section(title) {
                ForEach(events) { event in
                    NavigationLink {
                        YoungEventDetailView(youngId: event.youngId)
                    } label: {
                        YoungEventRow(event: event, basis: .activity)
                    }
                }
            }
        }
    }
}
