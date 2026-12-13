import SwiftUI

struct ExamCardView: View {
    let exam: Exam
    let date: Date

    var body: some View {
        let finished = exam.isFinished(at: date)
        VStack(alignment: .leading, spacing: 8) {
            ServerSectionIdentityView(
                courseName: exam.courseName.isEmpty ? nil : exam.courseName,
                teachers: [], code: exam.lessonCode, semester: nil
            )
            ExamTimeLabel(date: exam.startDate, clock: exam.clock)
            if !exam.detailLocation.isEmpty {
                Label(exam.detailLocation, systemImage: "mappin.and.ellipse")
                    .font(.subheadline)
            }
            if !exam.typeName.isEmpty || finished || exam.publishedStart != nil {
                HStack(alignment: .firstTextBaseline) {
                    if !exam.typeName.isEmpty {
                        Text(exam.typeName).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    ExamStatusLabel(exam: exam, date: date)
                        .fontWeight(.semibold)
                        .foregroundStyle(finished ? Color.secondary : Color.accentColor)
                        .multilineTextAlignment(.trailing)
                }
                .font(.subheadline)
            }
        }
        .padding(.vertical, 4)
        .environment(\.calendar, ProductCalendar.calendar)
        .environment(\.timeZone, ProductCalendar.timeZone)
    }
}

struct ExamTimeLabel: View {
    let date: Date?
    let clock: CampusTimeRange

    private var dateLabel: Text {
        if let date {
            return Text(date, format: .dateTime.year().month().day())
        }
        return Text("Date unavailable")
    }

    var body: some View {
        Label {
            let time = Text(clock.displayText).monospacedDigit()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    dateLabel
                    Text("·").foregroundStyle(.secondary).accessibilityHidden(true)
                    time
                }
                VStack(alignment: .leading, spacing: 4) {
                    dateLabel
                    time
                }
            }
        } icon: {
            Image(systemName: "calendar")
        }
        .font(.subheadline)
    }
}
