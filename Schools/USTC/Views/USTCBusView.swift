//
//  USTCBusView.swift
//  Life@USTC
//
//  Created by Ode on 2023/9/14.
//

import SwiftUI

struct USTCBusView: View {
    @AppStorage("showBeforeBus") private var showDeparted = true
    @AppStorage("ustcbusview_selected_routes") private var selectedRoutes: [Int] = []

    @State private var timetable = USTCBusTimetable()
    @State private var attempt = 0
    @State private var selectedDay: ServerBusDayType?
    @State private var showingSettings = false
    @State private var page = 0

    var body: some View {
        Group {
            if let data = timetable.data {
                TimelineView(.everyMinute) { context in
                    let today = ServerBusDayType(on: context.date)
                    let day = Binding(
                        get: { selectedDay ?? today },
                        set: { selectedDay = $0 == today ? nil : $0 }
                    )
                    pages(data, day: day, now: context.date)
                        .sheet(isPresented: $showingSettings) { settings(data, day: day) }
                }
            } else if timetable.failed {
                ContentUnavailableView {
                    Label("Couldn’t load the bus timetable.", systemImage: "bus")
                } actions: {
                    Button("Retry") { attempt += 1 }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ProgressView("Loading bus timetable…")
            }
        }
        .navigationTitle("Bus Timetable")
        .navigationBarTitleDisplayMode(.inline)
        .accountToolbar()
        .task(id: attempt) { await timetable.load() }
    }

    private func dayPicker(_ day: Binding<ServerBusDayType>) -> some View {
        Picker("Schedule Type", selection: day) {
            ForEach(ServerBusDayType.allCases, id: \.self) { type in
                Text(type.rawValue.capitalized.localized).tag(type)
            }
        }
    }

    private func pages(_ data: USTCBusData, day: Binding<ServerBusDayType>, now: Date) -> some View {
        let schedules = data.schedules(for: day.wrappedValue).filter {
            selectedRoutes.isEmpty || selectedRoutes.contains($0.route.id)
        }
        return VStack(spacing: 8) {
            HStack {
                dayPicker(day)
                    .pickerStyle(.segmented)
                Button {
                    showingSettings = true
                } label: {
                    Label("Bus Settings", systemImage: "line.3.horizontal.decrease.circle")
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("bus_timetable_settings")
            }
            .padding(.horizontal)
            .frame(maxWidth: 640)

            if schedules.isEmpty {
                ContentUnavailableView {
                    Label("No Routes Available", systemImage: "bus")
                } actions: {
                    Button("Configure Routes") { showingSettings = true }
                }
            } else {
                TabView(selection: $page) {
                    ForEach(Array(schedules.enumerated()), id: \.element.id) { index, schedule in
                        RouteCard(schedule: schedule, day: day.wrappedValue, now: now, showDeparted: $showDeparted)
                            .padding(.bottom, schedules.count > 1 ? 44 : 8)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: schedules.count > 1 ? .always : .never))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
            }
        }
        .onChange(of: day.wrappedValue) { page = 0 }
        .onChange(of: selectedRoutes) { page = 0 }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private func settings(_ data: USTCBusData, day: Binding<ServerBusDayType>) -> some View {
        NavigationStack {
            Form {
                Section {
                    dayPicker(day)
                    Toggle("Show Departed Buses", isOn: $showDeparted)
                } footer: {
                    if let notice = data.message, !notice.message.isEmpty {
                        if let link = notice.url, let url = URL(string: link), url.scheme == "https" {
                            Link(notice.message, destination: url)
                        } else {
                            Text(notice.message)
                        }
                    }
                }

                Section("Route Filter") {
                    Button("Show All Routes") { selectedRoutes = [] }
                        .disabled(selectedRoutes.isEmpty)
                    ForEach(data.routes) { route in
                        let selected = selectedRoutes.contains(route.id)
                        Button {
                            if selected {
                                selectedRoutes.removeAll { $0 == route.id }
                            } else {
                                selectedRoutes.append(route.id)
                            }
                        } label: {
                            HStack {
                                Text(route.description)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selected { Image(systemName: "checkmark") }
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .navigationTitle("Bus Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingSettings = false }
                }
            }
        }
    }
}

private struct RouteCard: View {
    let schedule: USTCRouteSchedule
    let day: ServerBusDayType
    let now: Date
    @Binding var showDeparted: Bool

    private var stops: [USTCCampus] { schedule.route.campuses }

    var body: some View {
        let trips = schedule.departures(on: day, at: now, showDeparted: showDeparted)
        ScrollView {
            VStack(spacing: 16) {
                Text(schedule.route.description)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                if let next = trips.next {
                    VStack(spacing: 4) {
                        Text("Next Departure")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                clock(next, 0)
                                Image(systemName: "arrow.right").font(.body)
                                clock(next, stops.count - 1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            VStack {
                                LabeledContent { clock(next, 0) } label: { Text("Depart") }
                                LabeledContent { clock(next, stops.count - 1) } label: { Text("Arrive") }
                            }
                        }
                        .font(.title2.bold())
                        .foregroundStyle(Color.accentColor)
                    }
                    .accessibilityElement(children: .combine)
                } else if trips.hidden || (!trips.rows.isEmpty && day == ServerBusDayType(on: now)) {
                    Text("No upcoming departures")
                        .foregroundStyle(.secondary)
                    if trips.hidden && trips.rows.isEmpty {
                        Button("Show Departed Buses") { showDeparted = true }
                            .buttonStyle(.bordered)
                    }
                } else if trips.rows.isEmpty {
                    Text("No trips for this selection.")
                        .foregroundStyle(.secondary)
                }
                if !trips.rows.isEmpty {
                    Divider()
                    ViewThatFits(in: .horizontal) {
                        grid(rows: trips.rows, next: trips.next)
                            .fixedSize(horizontal: true, vertical: false)
                        stopList(rows: trips.rows, next: trips.next)
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: 600)
        .padding(.horizontal)
    }

    @ViewBuilder
    private func clock(_ row: Int, _ stop: Int) -> some View {
        let value = schedule.time[row][stop]
        if let value, CampusTimeRange.hhmm(value[...]) != nil {
            Text(value).monospacedDigit()
        } else if value == nil && stop > 0 && stop < stops.count - 1 {
            Text("即停")
        } else {
            Text("Time unavailable")
        }
    }

    private func grid(rows: [Int], next: Int?) -> some View {
        Grid(horizontalSpacing: 16, verticalSpacing: 12) {
            GridRow {
                ForEach(stops.indices, id: \.self) { stop in
                    Text(stops[stop].name).font(.subheadline.weight(.semibold))
                }
            }
            ForEach(rows, id: \.self) { row in
                GridRow {
                    ForEach(stops.indices, id: \.self) { stop in clock(row, stop) }
                }
                .fontWeight(row == next ? .bold : .regular)
                .foregroundStyle(row == next ? Color.accentColor : Color.primary)
            }
        }
    }

    private func stopList(rows: [Int], next: Int?) -> some View {
        VStack(spacing: 12) {
            ForEach(rows, id: \.self) { row in
                if row != rows.first { Divider() }
                VStack {
                    ForEach(stops.indices, id: \.self) { stop in
                        LabeledContent { clock(row, stop) } label: { Text(stops[stop].name) }
                    }
                }
                .fontWeight(row == next ? .bold : .regular)
                .foregroundStyle(row == next ? Color.accentColor : Color.primary)
            }
        }
    }
}
