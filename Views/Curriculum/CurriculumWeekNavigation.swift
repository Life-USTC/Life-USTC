import Foundation

/// Follow the campus clock unless the student has chosen another week.
struct CurriculumWeekNavigation {
    private(set) var now: Date
    private var selectedDay: Date?

    init(now: Date) {
        self.now = now
    }

    var date: Date { selectedDay ?? now }
    var isCurrent: Bool { selectedDay == nil }

    func label(locale: Locale) -> String {
        let week = ProductCalendar.weekRange(containing: date)
        let lastDay = ProductCalendar.addingDays(-1, to: week.upperBound)
        let format = Date.IntervalFormatStyle(
            locale: locale, calendar: ProductCalendar.calendar, timeZone: ProductCalendar.timeZone
        ).year().month(.abbreviated).day()
        return (week.lowerBound..<lastDay).formatted(format)
    }

    mutating func updateClock(_ instant: Date) {
        now = instant
        if let selectedDay, ProductCalendar.weekRange(containing: selectedDay).contains(now) {
            self.selectedDay = nil
        }
    }

    mutating func showToday() {
        selectedDay = nil
    }

    mutating func move(byWeeks count: Int) {
        let target = ProductCalendar.addingDays(7 * count, to: date)
        selectedDay = ProductCalendar.weekRange(containing: now).contains(target) ? nil : target
    }

    mutating func swipe(from startX: CGFloat, translation: CGSize) {
        let dx = translation.width
        guard abs(dx) >= 20, abs(dx) > abs(translation.height) else { return }
        // Leave rightward swipes from the leading edge to the navigation stack.
        guard dx < 0 || startX >= 24 else { return }
        move(byWeeks: dx < 0 ? 1 : -1)
    }
}
