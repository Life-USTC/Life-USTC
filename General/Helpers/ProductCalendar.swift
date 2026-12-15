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

    static func clockLabel(for date: Date) -> String {
        date.formatted(campusClock)
    }

    static func minuteOfDay(_ date: Date) -> Int {
        let calendar = Self.calendar
        return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    static func weekdayLabel(for date: Date, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).weekday(.abbreviated))
    }

    static func shortDayLabel(for date: Date, locale: Locale, includingWeekday: Bool = false) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).month().day()
        return date.formatted(includingWeekday ? style.weekday(.abbreviated) : style)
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

    /// A widget can be rendered before its entry date. Campus midnight also
    /// changes the displayed day and week when no meeting starts or ends then.
    static func widgetDates(at now: Date, changes: [Date]) -> [Date] {
        let midnight = dayRange(containing: now).upperBound
        let horizon = addingDays(1, to: now)
        var dates: Set<Date> = [now, midnight]
        dates.formUnion(changes.filter { now < $0 && $0 <= horizon })
        return dates.sorted()
    }

    static func weekRange(containing date: Date) -> Range<Date> {
        let day = dayStart(date)
        let start = addingDays(1 - calendar.component(.weekday, from: day), to: day)
        return start ..< addingDays(7, to: start)
    }

    static func weekDays(containing date: Date, hideWeekend: Bool) -> [Date] {
        let sunday = weekRange(containing: date).lowerBound
        let offsets = hideWeekend ? 1..<6 : 0..<7
        return offsets.map { addingDays($0, to: sunday) }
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
