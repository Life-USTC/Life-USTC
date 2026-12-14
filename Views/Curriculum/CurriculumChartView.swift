//
//  CurriculumWeekView.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/8/20.
//

import Charts
import SwiftUI

private let fontSize: Double = 10

struct CurriculumChartView: View {
    @Environment(\.locale) private var locale
    var lectures: [Lecture]
    var referenceDate: Date
    var behavior: CurriculumBehavior
    var now: Date = .now

    @ChartContentBuilder
    private func mark(for lecture: Lecture, bounds: ClosedRange<Int>) -> some ChartContent {
        let day = ProductCalendar.dayStart(lecture.startDate)
        switch behavior.placement(start: lecture.startDate, end: lecture.endDate) {
        case let .interval(span):
            BarMark(
                xStart: .value("Start Time", span.lowerBound),
                xEnd: .value("End Time", span.upperBound),
                y: .value("Date", day, unit: .day)
            )
            .foregroundStyle((lecture.course?.color ?? .mint).opacity(0.4))
            .annotation(position: .overlay) {
                HStack {
                    Text(lecture.name.truncated(length: lecture.gridPeriods.count > 2 ? 6 : 4))
                    if !lecture.location.isEmpty {
                        Text(lecture.location).bold().monospaced()
                    }
                }
                .font(.subheadline)
                .lineLimit(1)
            }
        case let .marker(position):
            PointMark(x: .value("Time", position), y: .value("Date", day, unit: .day))
                .annotation(position: position < (bounds.lowerBound + bounds.upperBound) / 2 ? .trailing : .leading) {
                    Text(verbatim: "\(ProductCalendar.clockLabel(for: lecture.startDate)) \(lecture.name)")
                        .font(.caption)
                        .lineLimit(1)
                }
        }
    }

    var body: some View {
        let bounds = behavior.chartBounds
        let week = ProductCalendar.weekRange(containing: referenceDate)
        let isCurrentWeek = week.contains(now)
        let currentMinute = behavior.convertTo(ProductCalendar.minuteOfDay(now))
        Chart {
            if isCurrentWeek {
                BarMark(xStart: .value("Start Time", bounds.lowerBound),
                        xEnd: .value("End Time", bounds.upperBound),
                        y: .value("Date", ProductCalendar.dayStart(now), unit: .day))
                .foregroundStyle(Color.accentColor.opacity(0.2))
            }

            ForEach(lectures) { lecture in
                mark(for: lecture, bounds: bounds)
            }
        }
        .chartXAxis {
            AxisMarks(position: .top, values: behavior.shownTimes) { value in
                if let _hhmm = value.as(Int.self) {
                    let hhmm = behavior.convertFrom(_hhmm)
                    AxisValueLabel {
                        Text(
                            "\(hhmm / 60, specifier: "%02d"):\(hhmm % 60, specifier: "%02d")"
                        )
                        .font(.system(size: fontSize - 1))
                    }
                    AxisGridLine()
                }
            }

            if isCurrentWeek && bounds.contains(currentMinute) {
                AxisMarks(
                    position: .bottom,
                    values: [currentMinute]
                ) { _ in
                    AxisGridLine(stroke: .init(dash: []))
                        .foregroundStyle(.red)
                }
            }

            AxisMarks(position: .bottom, values: behavior.highLightTimes) {
                value in
                if let _hhmm = value.as(Int.self) {
                    let hhmm = behavior.convertFrom(_hhmm)
                    AxisValueLabel(anchor: .topTrailing) {
                        Text(
                            "\(hhmm / 60, specifier: "%02d"):\(hhmm % 60, specifier: "%02d")"
                        )
                        .foregroundColor(.blue)
                    }
                    AxisGridLine()
                        .foregroundStyle(.blue)
                }
            }
        }
        .chartXScale(domain: bounds)
        .chartYAxis {
            AxisMarks(position: .leading, values: .stride(by: .day)) { value in
                AxisGridLine()
                if let day = value.as(Date.self), week.contains(day) {
                    AxisValueLabel(centered: true) {
                        Text(ProductCalendar.weekdayLabel(for: day, locale: locale))
                    }
                }
            }
        }
        .chartYScale(domain: week.lowerBound ... week.upperBound)
        .environment(\.calendar, ProductCalendar.calendar)
        .environment(\.timeZone, ProductCalendar.timeZone)
        .if(lectures.isEmpty) {
            $0
                .redacted(reason: .placeholder)
                .blur(radius: 2)
                .overlay {
                    Text("No lectures this week")
                        .font(.system(.title2, design: .rounded))
                        .foregroundColor(.secondary)
                }
        }
    }
}
