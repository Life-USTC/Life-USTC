import SwiftUI

struct ExamListWidget: View {
    let exams: [Exam]
    let date: Date
    let numberToShow: Int

    var body: some View {
        Group {
            if exams.isEmpty {
                ContentUnavailableView(
                    "No Exams",
                    systemImage: "calendar.badge.checkmark"
                )
            } else {
                VStack(spacing: 0) {
                    HStack(alignment: .bottom) {
                        ExamTitleView()
                        Spacer()

                        Text(String(format: "Total: %@".localized, exams.count.formatted()))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.bottom, 10)

                    ViewThatFits(in: .vertical) {
                        ForEach(Array(exams.prefix(numberToShow).indices.reversed()), id: \.self) { last in
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(exams.prefix(through: last), id: \.id) { exam in
                                    ExamView(exam: exam, date: date)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Spacer(minLength: 0)
                }
            }
        }
    }
}
