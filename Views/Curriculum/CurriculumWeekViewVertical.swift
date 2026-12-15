import SwiftUI

struct CurriculumWeekContents {
    enum State: Equatable {
        case empty, weekendHidden, visible
    }

    let days: [Date]
    let byDay: [Date: [Lecture]]
    let state: State

    init(lectures: [Lecture], referenceDate: Date, hideWeekend: Bool) {
        let week = ProductCalendar.weekRange(containing: referenceDate)
        let days = ProductCalendar.weekDays(containing: referenceDate, hideWeekend: hideWeekend)
        let groups = Dictionary(grouping: lectures.filter { week.contains($0.startDate) }) {
            ProductCalendar.dayStart($0.startDate)
        }
        self.days = days
        byDay = groups
        if groups.isEmpty {
            state = .empty
        } else {
            state = days.contains { groups[$0] != nil } ? .visible : .weekendHidden
        }
    }
}

struct CurriculumWeekViewVertical: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    let lectures: [Lecture]
    let referenceDate: Date
    @Binding var hideWeekend: Bool

    var body: some View {
        let week = CurriculumWeekContents(
            lectures: lectures, referenceDate: referenceDate, hideWeekend: hideWeekend
        )
        Group {
            switch week.state {
            case .empty, .weekendHidden:
                VStack(spacing: 12) {
                    Image(systemName: "calendar")
                        .font(.title)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    if week.state == .weekendHidden {
                        Text("Only weekend classes this week")
                            .font(.headline)
                        Button("Show weekend") { hideWeekend = false }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("curriculum.week.showWeekend")
                    } else {
                        Text("No lectures this week")
                            .font(.headline)
                            .accessibilityIdentifier("curriculum.week.empty")
                    }
                }
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .visible:
                if dynamicTypeSize.isAccessibilitySize {
                    agenda(week)
                } else {
                    grid(week)
                }
            }
        }
        .contentShape(Rectangle())
    }

    private func agenda(_ week: CurriculumWeekContents) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(week.days, id: \.self) { day in
                if let lectures = week.byDay[day] {
                    let heading = ProductCalendar.shortDayLabel(for: day, locale: locale, includingWeekday: true)
                    ViewThatFits(in: .horizontal) {
                        Text(heading).fixedSize()
                        VStack(alignment: .leading, spacing: 0) {
                            Text(ProductCalendar.shortDayLabel(for: day, locale: locale))
                            Text(ProductCalendar.weekdayLabel(for: day, locale: locale))
                        }
                    }
                    .font(.headline)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(heading))
                    .accessibilityAddTraits(.isHeader)
                    ForEach(lectures) { lecture in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(lecture.name).font(.headline)
                            ViewThatFits(in: .horizontal) {
                                Text(lecture.timeRangeLabel(locale: locale)).fixedSize()
                                Text(lecture.timeRangeLabel(locale: locale, separator: " –\n"))
                            }
                            .monospacedDigit()
                            if !lecture.location.isEmpty { Text(lecture.location) }
                            if !lecture.teacherName.isEmpty { Text(lecture.teacherName) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) {
                            Capsule().fill(lecture.color).frame(width: 4)
                        }
                        .lectureSheet(lecture: lecture)
                    }
                }
            }
        }
        .padding()
    }

    private func grid(_ week: CurriculumWeekContents) -> some View {
        let today = ProductCalendar.dayStart(.now)
        return HStack(alignment: .top, spacing: 0) {
            ForEach(week.days, id: \.self) { day in
                VStack(spacing: 4) {
                    Text(ProductCalendar.weekdayLabel(for: day, locale: locale))
                        .font(.caption)
                        .accessibilityLabel(Text(day, style: .date))

                    GeometryReader { grid in
                        let unit = grid.size.height / CGFloat(USTCTeachingPeriods.count)
                        ZStack(alignment: .top) {
                            if today == day {
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(.primary.opacity(0.05))
                            }
                            ForEach(USTCTeachingPeriods.breakAfter, id: \.self) { boundary in
                                Rectangle()
                                    .fill(Color.accentColor.opacity(0.4))
                                    .frame(height: 1)
                                    .offset(y: CGFloat(boundary) * unit)
                            }
                            ForEach(week.byDay[day, default: []]) { lecture in
                                let periods = lecture.gridPeriods
                                LectureCardView(lecture: lecture, showDetails: periods.count >= 2)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: max(0, CGFloat(periods.count) * unit - 4))
                                    .padding(.horizontal, 2)
                                    .offset(y: CGFloat(periods.lowerBound - 1) * unit + 2)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                }
            }
        }
    }
}
