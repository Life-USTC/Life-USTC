//
//  CurriculumBehavior.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/8/24.
//

import Foundation

/// Configuration for curriculum display behavior
/// Controls which time slots are shown and highlighted, and time conversion functions
struct CurriculumBehavior {
    /// Time slots to show in the curriculum view (e.g., [1, 2, 3, 4, 5])
    var shownTimes: [Int] = []

    /// Time slots to highlight (e.g., current class time)
    var highLightTimes: [Int] = []

    /// Function to convert time slot index for display
    /// Default is identity function { $0 }
    var convertTo: (Int) -> Int = { $0 }

    /// Function to convert from displayed time back to internal representation
    /// Default is identity function { $0 }
    var convertFrom: (Int) -> Int = { $0 }

    var chartBounds: ClosedRange<Int> {
        let marks = shownTimes + highLightTimes
        return (marks.min() ?? 0)...(marks.max() ?? 1440)
    }

    enum Placement: Equatable {
        case interval(ClosedRange<Int>)
        case marker(Int)
    }

    func placement(start: Date, end: Date) -> Placement {
        let bounds = chartBounds
        let first = convertTo(ProductCalendar.minuteOfDay(start))
        let last = convertTo(ProductCalendar.minuteOfDay(end))
        guard end > start, ProductCalendar.dayRange(containing: start).contains(end),
              bounds.contains(first), bounds.contains(last), first < last else {
            return .marker(min(bounds.upperBound, max(bounds.lowerBound, first)))
        }
        return .interval(first...last)
    }
}
