import SwiftUI

struct ExamView: View {
    let exam: Exam
    let date: Date

    var examColor: Color {
        exam.daysLeft(at: date) <= 7 ? .red.opacity(0.8) : exam.color.opacity(0.8)
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(exam.courseName)
                    .font(.headline)
                    .fontWeight(.bold)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(exam.startDate, format: .dateTime.day().month())
                    if !exam.classRoomName.isEmpty {
                        Text("·")
                        Text(exam.classRoomName).bold()
                    }
                }
                .lineLimit(1)
                .font(.footnote)
                .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing) {
                ExamStatusLabel(exam: exam, date: date)
                    .font(.subheadline.bold())
                    .foregroundStyle(exam.isFinished(at: date) ? Color.secondary : examColor)

                Text(exam.clock.displayText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 10)
        .padding(.vertical, 5)
        .background {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(examColor)
                    .frame(width: 5)
                RoundedCornersShape(corners: [.topRight, .bottomRight], radius: 5)
                    .fill(examColor.opacity(0.05))
            }
        }
        .environment(\.calendar, ProductCalendar.calendar)
        .environment(\.timeZone, ProductCalendar.timeZone)
        .if(exam.isFinished(at: date)) {
            $0.grayscale(1.0)
        }
    }
}

struct ExamStatusLabel: View {
    let exam: Exam
    let date: Date

    var body: some View {
        if exam.isFinished(at: date) {
            Text("Ended")
        } else if let start = exam.publishedStart {
            if start > date {
                Text(start, style: .relative)
            } else if exam.publishedEnd != nil {
                Text("In progress")
            } else {
                Text("Started")
            }
        }
    }
}
