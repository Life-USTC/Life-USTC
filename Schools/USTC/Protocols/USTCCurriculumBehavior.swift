//
//  CurriculumDelegate.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/2/24.
//

import Foundation

enum USTCTeachingPeriods {
    private static let starts = [
        7 * 60 + 50, 8 * 60 + 40, 9 * 60 + 45, 10 * 60 + 35, 11 * 60 + 25,
        14 * 60, 14 * 60 + 50, 15 * 60 + 55, 16 * 60 + 45, 17 * 60 + 35,
        19 * 60 + 30, 20 * 60 + 20, 21 * 60 + 10,
    ]
    static let count = starts.count
    static let breakAfter = [5, 10]

    // Preserve every period and compress only the two long breaks on the chart.
    private static let lessonLength = 45
    private static let displayedBreak = 5
    private static let breaks = breakAfter.map { (starts[$0 - 1] + lessonLength)..<starts[$0] }

    static func chartMinute(_ minute: Int) -> Int {
        var removed = 0
        for gap in breaks {
            guard minute >= gap.lowerBound else { break }
            if gap.contains(minute) {
                return gap.lowerBound - removed + (minute - gap.lowerBound) * displayedBreak / gap.count
            }
            removed += gap.count - displayedBreak
        }
        return minute - removed
    }

    static func clockMinute(_ position: Int) -> Int {
        var removed = 0
        for gap in breaks {
            let start = gap.lowerBound - removed
            guard position >= start else { break }
            if position < start + displayedBreak {
                return gap.lowerBound + (position - start) * gap.count / displayedBreak
            }
            removed += gap.count - displayedBreak
        }
        return position + removed
    }

    static func published(first: Int?, last: Int?) -> ClosedRange<Int>? {
        guard let first, let last, first >= 1, last <= count, first <= last else { return nil }
        return first...last
    }

    /// Keep valid university units. A missing or zero unit affects only card placement.
    static func placement(start: Date, end: Date, first: Int? = nil, last: Int? = nil) -> ClosedRange<Int> {
        if let units = published(first: first, last: last) { return units }
        func period(at date: Date) -> Int {
            let minute = ProductCalendar.minuteOfDay(date)
            return max(1, starts.prefix { $0 <= minute }.count)
        }
        let validFirst = first.flatMap { (1...count).contains($0) ? $0 : nil }
        let validLast = last.flatMap { (1...count).contains($0) ? $0 : nil }
        let lower = validFirst ?? min(period(at: start), validLast ?? count)
        guard end > start else { return lower...lower }
        if let validLast, validLast >= lower { return lower...validLast }
        if end >= ProductCalendar.dayRange(containing: start).upperBound { return lower...count }
        // The next period is excluded when a lecture ends exactly as it starts.
        return lower...max(lower, period(at: end.addingTimeInterval(-0.001)))
    }
}

extension CurriculumBehavior {
    static var ustc: CurriculumBehavior {
        let ticks = [7 * 60 + 50, 9 * 60 + 45, 11 * 60 + 20, 14 * 60,
                     15 * 60 + 55, 17 * 60 + 30, 19 * 60 + 30, 21 * 60 + 5]
        let ends = [12 * 60 + 10, 18 * 60 + 20, 21 * 60 + 55]
        return CurriculumBehavior(
            shownTimes: ticks.map(USTCTeachingPeriods.chartMinute),
            highLightTimes: ends.map(USTCTeachingPeriods.chartMinute),
            convertTo: USTCTeachingPeriods.chartMinute,
            convertFrom: USTCTeachingPeriods.clockMinute
        )
    }
}
