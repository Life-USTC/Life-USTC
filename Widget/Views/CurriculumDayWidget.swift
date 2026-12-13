import SwiftUI

struct CurriculumDayWidget: View {
    @Environment(\.locale) private var locale
    let lecture: Lecture?

    private func mainView(_ lecture: Lecture) -> some View {
        VStack(alignment: .leading) {
            HStack {
                CurriculumTitleView()

                Text(lecture.location)
                    .font(.callout)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .foregroundColor(.mint)
            }
            .padding(.bottom, 3)

            Text(lecture.name)
                .lineLimit(2)
                .fontWeight(.bold)

            Spacer()

            HStack {
                Text(ProductCalendar.clockLabel(for: lecture.startDate))
                    .font(.title3)
                    .fontWeight(.semibold)
                    .foregroundColor(.mint)
                Spacer(minLength: 4)
                Text(ProductCalendar.shortDayLabel(for: lecture.startDate, locale: locale))
                    .font(.caption)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            HStack {
                Text(ProductCalendar.clockLabel(for: lecture.endDate))
                Spacer()
                Text(lecture.teacherName)
                    .lineLimit(1)
            }
            .font(.subheadline)
            .fontWeight(.regular)
            .foregroundColor(.gray.opacity(0.8))
        }
    }

    var body: some View {
        Group {
            if let lecture {
                mainView(lecture)
            } else {
                ContentUnavailableView(
                    "No upcoming lectures",
                    systemImage: "moon.stars"
                )
            }
        }
        .dynamicTypeSize(.medium)
    }
}
