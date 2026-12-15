//
//  DateExtension.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2022/12/18.
//

import SwiftUI

/// Operator overload to add DateComponents to a Date
/// - Parameters:
///   - lhs: The base Date
///   - rhs: DateComponents to add
/// - Returns: New Date with components added
func + (lhs: Date, rhs: DateComponents) -> Date {
    Calendar.current.date(byAdding: rhs, to: lhs)!
}

extension Date {
    /// Calculate total minutes since midnight
    /// - Returns: Number of minutes (hour * 60 + minute)
    var minutesSinceMidnight: Int {
        let components = Calendar.current.dateComponents(
            [.hour, .minute],
            from: self
        )
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    /// Convenience method to add date components
    /// - Parameters:
    ///   - year: Years to add (default 0)
    ///   - month: Months to add (default 0)
    ///   - day: Days to add (default 0)
    /// - Returns: New Date with components added
    func add(year: Int = 0, month: Int = 0, day: Int = 0) -> Date {
        self + DateComponents(year: year, month: month, day: day)
    }

    /// Returns Sunday midnight in the product's Asia/Shanghai calendar.
    func startOfWeek() -> Date {
        ProductCalendar.weekRange(containing: self).lowerBound
    }
}

/// Enable @AppStorage to store Date values
/// Stores dates as time intervals since reference date
extension Date: @retroactive RawRepresentable {
    public var rawValue: String { timeIntervalSinceReferenceDate.description }

    public init?(rawValue: String) {
        self = Date(timeIntervalSinceReferenceDate: Double(rawValue) ?? 0.0)
    }
}
