import Foundation

/// Gregorian/Shanghai civil-date boundaries shared by the app and Widget.
/// Every product week starts Sunday; persisted event timestamps stay unchanged.
enum ProductCalendar {
    static let timeZone = TimeZone(identifier: "Asia/Shanghai")!
    private static let campusDay = Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()
    private static let campusClock = Date.VerbatimFormatStyle(
        format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
        locale: Locale(identifier: "en_US_POSIX"), timeZone: timeZone, calendar: calendar
    )

    static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = timeZone
        value.firstWeekday = 1
        value.minimumDaysInFirstWeek = 1
        return value
    }

    static func dayStart(_ date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    /// A date without a clock is a campus day. A timestamp carries its own offset.
    static func date(from value: String) -> Date? {
        let day = String(value.prefix(10))
        guard let date = day.wholeMatch(of: campusDay)?.output,
              date.formatted(campusDay) == day else { return nil }
        if value == day { return date }
        return value.wholeMatch(of: Date.ISO8601FormatStyle())?.output
            ?? value.wholeMatch(of: Date.ISO8601FormatStyle(includingFractionalSeconds: true))?.output
    }

    static func dayLabel(for value: String?) -> String? {
        value.flatMap(date(from:))?.formatted(campusDay)
    }

    static func dateTimeLabel(for date: Date) -> String {
        "\(date.formatted(campusDay)) \(date.formatted(campusClock))"
    }

    static func addingDays(_ days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date)!
    }

    static func dayRange(containing date: Date) -> Range<Date> {
        let start = dayStart(date)
        return start ..< addingDays(1, to: start)
    }

    /// All-day events float with the device. Preserve the campus day, not its GMT offset.
    static func dayForExport(containing date: Date, in timeZone: TimeZone) -> DateInterval? {
        var destination = calendar
        destination.timeZone = timeZone
        var components = calendar.dateComponents([.year, .month, .day], from: date)
        components.hour = 12
        guard let noon = destination.date(from: components) else { return nil }
        return destination.dateInterval(of: .day, for: noon)
    }

    static func weekRange(containing date: Date) -> Range<Date> {
        let day = dayStart(date)
        let start = addingDays(1 - calendar.component(.weekday, from: day), to: day)
        return start ..< addingDays(7, to: start)
    }

    /// Labels the selected calendar week, not a meeting's stored teaching week.
    /// A display row can extend outside the term; it never creates meetings.
    static func teachingWeekNumber(
        containing date: Date, semesterStart: Date, semesterEnd: Date
    ) -> Int? {
        guard semesterStart > .distantPast, semesterEnd < .distantFuture,
              semesterStart <= semesterEnd else { return nil }
        let week = weekRange(containing: date)
        guard week.upperBound > dayStart(semesterStart),
              week.lowerBound <= dayStart(semesterEnd) else { return nil }
        let first = weekRange(containing: semesterStart).lowerBound
        let days = calendar.dateComponents([.day], from: first, to: week.lowerBound).day!
        return days / 7 + 1
    }
}
