import SwiftUI

struct LectureCardView: View {
    let lecture: Lecture
    let showDetails: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5)
                .fill(lecture.color.opacity(0.2))
                .overlay {
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color.accentColor.opacity(0.2), lineWidth: 1)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(ProductCalendar.clockLabel(for: lecture.startDate))
                    .font(.system(.caption2, design: .monospaced, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(2)

                Group {
                    Text(lecture.name)
                        .lineLimit(2)
                        .font(.caption2)
                        .layoutPriority(1)
                    if !lecture.location.isEmpty {
                        Text(lecture.location)
                            .lineLimit(2)
                            .font(.system(.caption, design: .monospaced))
                    }
                }

                Spacer(minLength: 0)

                if showDetails {
                    VStack(alignment: .trailing, spacing: 2) {
                        if !lecture.teacherName.isEmpty {
                            Text(lecture.teacherName)
                                .lineLimit(1)
                                .font(.caption2)
                                .minimumScaleFactor(0.8)
                        }

                        Text(ProductCalendar.clockLabel(for: lecture.endDate))
                            .font(.system(.caption2, design: .monospaced, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .hStackTrailing()
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
        }
        .lectureSheet(lecture: lecture)
    }
}
