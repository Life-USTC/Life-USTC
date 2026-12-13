import SwiftUI

struct ExamDayWidget: View {
    let exam: Exam?
    let date: Date

    private func mainView(_ exam: Exam) -> some View {
        VStack(alignment: .leading) {
            HStack {
                ExamTitleView()

                Text(exam.classRoomName)
                    .font(.callout)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .foregroundColor(.blue)
            }
            .padding(.bottom, 3)

            Text(exam.courseName)
                .lineLimit(2)
                .fontWeight(.bold)

            Spacer()

            ExamStatusLabel(exam: exam, date: date)
                .foregroundColor(exam.daysLeft(at: date) <= 7 ? .red.opacity(0.8) : .blue.opacity(0.8))
                .font(.title3)
                .fontWeight(.semibold)

            VStack(alignment: .leading, spacing: 2) {
                Text(exam.startDate, format: .dateTime.day().month())
                Text(exam.clock.displayText).monospacedDigit()
            }
            .font(.subheadline)
            .fontWeight(.regular)
            .foregroundStyle(.secondary)
        }
        .if(exam.isFinished(at: date)) {
            $0.grayscale(1.0)
        }
    }

    var body: some View {
        Group {
            if let exam {
                mainView(exam)
            } else {
                ContentUnavailableView(
                    "No Exams",
                    systemImage: "calendar.badge.checkmark"
                )
            }
        }
        .environment(\.calendar, ProductCalendar.calendar)
        .environment(\.timeZone, ProductCalendar.timeZone)
    }
}
