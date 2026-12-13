import Foundation

/// The published HHmm values are optional independently of the campus date.
struct CampusTimeRange {
    let start: Int?
    let end: Int?

    init(start: Int?, end: Int?) {
        self.start = start.flatMap(Self.validTime)
        self.end = end.flatMap(Self.validTime)
    }

    init(startDate: Date?, endDate: Date?) {
        let calendar = ProductCalendar.calendar
        func time(_ date: Date) -> Int {
            calendar.component(.hour, from: date) * 100 + calendar.component(.minute, from: date)
        }
        self.init(start: startDate.map(time), end: endDate.map(time))
    }

    private static func validTime(_ time: Int) -> Int? {
        (0...2359).contains(time) && time % 100 < 60 ? time : nil
    }

    /// Both the catalog and the school portal publish clocks as H:mm or HH:mm.
    static func hhmm(_ text: Substring) -> Int? {
        let parts = text.split(omittingEmptySubsequences: false) { $0 == ":" || $0 == "：" }
        guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        return validTime(hour * 100 + minute)
    }

    var isOvernight: Bool {
        guard let start, let end else { return false }
        return end < start
    }

    private func date(_ time: Int, on day: Date) -> Date? {
        ProductCalendar.calendar.date(bySettingHour: time / 100, minute: time % 100, second: 0, of: day)
    }

    func startDate(on day: Date) -> Date? {
        start.flatMap { date($0, on: day) }
    }

    func endDate(on day: Date) -> Date? {
        guard let end else { return nil }
        return date(end, on: isOvernight ? ProductCalendar.addingDays(1, to: day) : day)
    }

    /// Exam filtering only. Never present this fallback as a published time.
    func completion(on day: Date) -> Date {
        endDate(on: day) ?? ProductCalendar.dayRange(containing: day).upperBound.addingTimeInterval(-0.001)
    }

    /// WidgetKit renders future entries ahead of time. Include campus midnight even
    /// when no exam has an explicit endpoint, so date-only exams leave the list.
    static func widgetDates(at now: Date, changes: [Date]) -> [Date] {
        let midnight = ProductCalendar.dayRange(containing: now).upperBound
        let horizon = ProductCalendar.addingDays(1, to: now)
        var dates: Set<Date> = [now, midnight]
        dates.formUnion(changes.filter { now < $0 && $0 <= horizon })
        return dates.sorted()
    }

    var displayText: String {
        func format(_ time: Int) -> String {
            String(format: "%02d:%02d", time / 100, time % 100)
        }
        switch (start, end) {
        case let (start?, end?):
            if isOvernight {
                return String(format: NSLocalizedString("%@ – %@ (next day)", comment: "Overnight schedule"),
                              format(start), format(end))
            }
            return "\(format(start)) – \(format(end))"
        case let (start?, nil):
            return String(format: NSLocalizedString("Starts %@", comment: "Published start"), format(start))
        case let (nil, end?):
            return String(format: NSLocalizedString("Ends %@", comment: "Published end"), format(end))
        case (nil, nil):
            return NSLocalizedString("Time unavailable", comment: "Time pending")
        }
    }
}
