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

    @State private var today = Date.now
    @State private var selectedWeek: Date?
    var referenceDate: Date { selectedWeek ?? today }
    var todayStart: Date { ProductCalendar.dayStart(referenceDate) }
    var weekStart: Date { todayStart.startOfWeek() }
    var weekEnd: Date { ProductCalendar.weekRange(containing: referenceDate).upperBound }

    var isCurrentWeek: Bool {
        ProductCalendar.weekRange(containing: referenceDate).contains(today)
    }

    var currentSemester: Semester? {
        semesters.first { $0.containsCampusDay(referenceDate) }
            ?? semesters.first {
                ProductCalendar.teachingWeekNumber(
                    containing: referenceDate, semesterStart: $0.startDate, semesterEnd: $0.endDate
                ) != nil
            }
    }

    var weekNumber: Int? {
        guard let currentSemester else { return nil }
        return ProductCalendar.teachingWeekNumber(
            containing: referenceDate,
            semesterStart: currentSemester.startDate, semesterEnd: currentSemester.endDate
        )
    }

    @ViewBuilder
    var detailBarView: some View {
        HStack {
            Text(currentSemester?.name ?? "All".localized)

            Spacer()

            if isCurrentWeek {
                if let weekNumber {
                    Text(String(format: "Week %@".localized, String(weekNumber)))
                }
            } else {
                if let weekNumber {
                    Text(String(format: "Week %@ [NOT CURRENT]".localized, String(weekNumber)))
                } else {
                    Text("[NOT CURRENT]")
                }
            }

            Spacer()

            Text(weekStart ... ProductCalendar.addingDays(-1, to: weekEnd))
        }
        .font(.system(.caption2, design: .monospaced, weight: .light))
        .padding(.horizontal, 20)
    }

    var body: some View {
        VStack {
            detailBarView

            CurriculumWeekView(
                referenceDate: referenceDate, now: today,
                showLandscape: showLandscape, hideWeekend: hideWeekend
            )
        }
        .navigationTitle("Curriculum")
        .accountToolbar()
        .task(id: scenePhase == .active ? showLandscape : nil) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                let now = Date.now
                today = now
                // Only the landscape chart has a moving current-time line.
                let interval: Calendar.Component = showLandscape ? .minute : .day
                guard let tick = ProductCalendar.calendar.dateInterval(of: interval, for: now) else { return }
                do { try await Task.sleep(for: .seconds(tick.end.timeIntervalSince(now))) }
                catch { return }
            }
        }
        .task {
            Task {
                try await Curriculum.update()
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !showLandscape {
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

                Button {
                    Task {
                        try await Curriculum.update()
                    }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }

                Button {
                    showCurriculumDetails = true
                } label: {
                    Label("Details", systemImage: "info.circle")
                }
            }
        }
        .highPriorityGesture(
            DragGesture(minimumDistance: 20, coordinateSpace: .global)
                .onEnded { value in
                    if abs(value.translation.width) < 20 {  // too small a swipe
                        return
                    }

                    let next = ProductCalendar.addingDays(value.translation.width < 0 ? 7 : -7, to: referenceDate)
                    selectedWeek = ProductCalendar.weekRange(containing: next).contains(today) ? nil : next
                }
        )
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

private struct CurriculumWeekView: View {
    @Query private var lectures: [Lecture]
    let referenceDate: Date
    let now: Date
    let showLandscape: Bool
    let hideWeekend: Bool

    init(referenceDate: Date, now: Date, showLandscape: Bool, hideWeekend: Bool) {
        self.referenceDate = referenceDate
        self.now = now
        self.showLandscape = showLandscape
        self.hideWeekend = hideWeekend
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
                lectures: lectures, referenceDate: referenceDate, hideWeekend: hideWeekend
            )
        }
    }
}
