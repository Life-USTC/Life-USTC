//
//  CurriculumDetailView.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2022/12/19.
//

import Charts
import EventKit
import SwiftData
import SwiftUI

struct CurriculumDetailView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("HideWeekendinCurriculum") var hideWeekend = true

    @Query(sort: \Semester.startDate, order: .forward) var semesters: [Semester]

    @State var showLandscape: Bool = {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return false
        }
        return UIDevice.current.orientation.isLandscape
    }()
    @State var showCurriculumDetails = false
    @State private var refresh = LocalLearningRefresh()

    @State private var week = CurriculumWeekNavigation(now: .now)

    private var showChart: Bool { showLandscape && !dynamicTypeSize.isAccessibilitySize }

    private var currentSemester: Semester? {
        semesters.first { $0.containsCampusDay(week.date) }
            ?? semesters.first {
                ProductCalendar.teachingWeekNumber(
                    containing: week.date, semesterStart: $0.startDate, semesterEnd: $0.endDate
                ) != nil
            }
    }

    private var timetable: some View {
        VStack {
            CurriculumWeekHeader(week: $week, semester: currentSemester)

            CurriculumWeekView(
                referenceDate: week.date, now: week.now,
                showLandscape: showChart, hideWeekend: $hideWeekend
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 20).onEnded { value in
                    week.swipe(from: value.startLocation.x, translation: value.translation)
                }
            )
        }
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                GeometryReader { viewport in
                    ScrollView {
                        timetable.frame(minHeight: viewport.size.height, alignment: .top)
                    }
                    .id(ProductCalendar.weekRange(containing: week.date).lowerBound)
                }
            } else {
                timetable
            }
        }
        .navigationTitle("Curriculum")
        .accountToolbar()
        .task(id: scenePhase == .active ? showChart : nil) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                let now = Date.now
                week.updateClock(now)
                // Only the landscape chart has a moving current-time line.
                let interval: Calendar.Component = showChart ? .minute : .day
                guard let tick = ProductCalendar.calendar.dateInterval(of: interval, for: now) else { return }
                do { try await Task.sleep(for: .seconds(tick.end.timeIntervalSince(now))) }
                catch { return }
            }
        }
        .task {
            _ = await refresh.run(Curriculum.update)
        }
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !showChart {
                    Button {
                        hideWeekend.toggle()
                    } label: {
                        Label(
                            hideWeekend ? "Show weekend" : "Hide weekend",
                            systemImage: hideWeekend
                                ? "distribute.horizontal.center" : "distribute.horizontal.center.fill"
                        )
                    }
                }

                CalendarExportButton(export: .curriculum)

                CurriculumRefreshButton(refresh: refresh)

                Button {
                    showCurriculumDetails = true
                } label: {
                    Label("Details", systemImage: "info.circle")
                }
            }
        }
        .onRotate { newOrientation in
            if UIDevice.current.userInterfaceIdiom == .pad {
                showLandscape = false
                return
            }

            if newOrientation.isFlat {
                return
            }

            showLandscape = newOrientation.isLandscape
        }
        .sheet(isPresented: $showCurriculumDetails) {
            NavigationStack {
                CurriculumListView(
                    refresh: refresh,
                    dismissAction: {
                        showCurriculumDetails = false
                    }
                )
            }
        }
        .environment(\.calendar, ProductCalendar.calendar)
        .environment(\.timeZone, ProductCalendar.timeZone)
    }
}

struct CurriculumWeekHeader: View {
    @Environment(\.locale) private var locale
    @Binding var week: CurriculumWeekNavigation
    let semester: Semester?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                summary.fixedSize()
                Spacer(minLength: 0)
                controls.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                summary.fixedSize(horizontal: false, vertical: true)
                controls.frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 16)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(week.label(locale: locale))
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("curriculum.week.range")
            if let semester {
                Group {
                    if let number = ProductCalendar.teachingWeekNumber(
                        containing: week.date, semesterStart: semester.startDate, semesterEnd: semester.endDate
                    ) {
                        let weekNumber = Text("Week \(String(number))")
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 4) {
                                Text(semester.name)
                                Text("·").accessibilityHidden(true)
                                weekNumber
                            }
                            .fixedSize()
                            VStack(alignment: .leading, spacing: 0) {
                                Text(semester.name)
                                weekNumber
                            }
                        }
                    } else {
                        Text(semester.name)
                    }
                }
                .font(.caption)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button { week.move(byWeeks: -1) } label: {
                Label("Previous week", systemImage: "chevron.backward")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("curriculum.week.previous")
            Button { week.showToday() } label: {
                Text("Today")
                    .frame(minWidth: 52, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(week.isCurrent)
            .accessibilityIdentifier("curriculum.week.today")
            Button { week.move(byWeeks: 1) } label: {
                Label("Next week", systemImage: "chevron.forward")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("curriculum.week.next")
        }
        .font(.subheadline.weight(.medium))
    }
}

private struct CurriculumWeekView: View {
    @Query private var lectures: [Lecture]
    let referenceDate: Date
    let now: Date
    let showLandscape: Bool
    @Binding var hideWeekend: Bool

    init(referenceDate: Date, now: Date, showLandscape: Bool, hideWeekend: Binding<Bool>) {
        self.referenceDate = referenceDate
        self.now = now
        self.showLandscape = showLandscape
        _hideWeekend = hideWeekend
        let week = ProductCalendar.weekRange(containing: referenceDate)
        _lectures = Query(Lecture.scheduled(startingIn: week))
    }

    var body: some View {
        if showLandscape {
            CurriculumChartView(
                lectures: lectures,
                referenceDate: referenceDate,
                behavior: SchoolSystem.current.curriculumBehavior,
                now: now
            )
        } else {
            CurriculumWeekViewVertical(
                lectures: lectures, referenceDate: referenceDate, hideWeekend: $hideWeekend
            )
        }
    }
}
