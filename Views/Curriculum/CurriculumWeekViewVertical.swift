import SwiftUI

struct CurriculumWeekViewVertical: View {
    @Environment(\.locale) private var locale
    let lectures: [Lecture]
    let referenceDate: Date
    let hideWeekend: Bool

    var body: some View {
        let days = ProductCalendar.weekDays(containing: referenceDate, hideWeekend: hideWeekend)
        let today = ProductCalendar.dayStart(.now)
        let byDay = Dictionary(grouping: lectures) { ProductCalendar.dayStart($0.startDate) }
        HStack(alignment: .top, spacing: 0) {
            ForEach(days, id: \.self) { day in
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
                            ForEach(byDay[day, default: []]) { lecture in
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
        .contentShape(Rectangle())
    }
}
