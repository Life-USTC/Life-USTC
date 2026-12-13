//
//  LectureSheetModifier.swift
//  Life@USTC
//
//  Created by TianKai Ma on 2024/4/15.
//

import SwiftUI

struct LectureSheetView: View {
    @Environment(\.locale) private var locale
    let lecture: Lecture

    @State private var buildingImageURL: URL?

    var body: some View {
        ScrollView {
            VStack {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top) {
                        lectureInfoSection.fixedSize(horizontal: true, vertical: false)
                        Spacer()
                        courseDetailsSection.fixedSize(horizontal: true, vertical: false)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        lectureInfoSection
                        courseDetailsSection
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding([.top, .horizontal])

                buildingImageSection
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .environment(\.calendar, ProductCalendar.calendar)
        .environment(\.timeZone, ProductCalendar.timeZone)
        .task {
            guard !lecture.location.isEmpty else { return }
            buildingImageURL = try? await BuildingImgMapping.getImageURL(for: lecture.location)
        }
    }

    var lectureInfoSection: some View {
        VStack(alignment: .leading) {
            titleView

            Text(lecture.startDate, style: .date)
                .font(.subheadline)
            HStack {
                Text(verbatim: lecture.timeRangeLabel(locale: locale))
                if let periods = USTCTeachingPeriods.published(first: lecture.startIndex, last: lecture.endIndex) {
                    Text(verbatim: "(\(periods.lowerBound)–\(periods.upperBound))")
                }
            }
            .foregroundStyle(.secondary)
            .bold()

            if !lecture.location.isEmpty {
                Label(lecture.location, systemImage: "mappin.and.ellipse")
                    .foregroundStyle(.secondary)
                    .bold()
            }
        }
    }

    var titleView: some View {
        Text(lecture.name)
            .font(.title2.bold())
            .fixedSize(horizontal: false, vertical: true)
    }

    var courseDetailsSection: some View {
        VStack(alignment: .leading) {
            if !lecture.teacherName.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Text("Teacher: ")
                        .foregroundStyle(.secondary)
                    Text(lecture.teacherName)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let credit = lecture.course?.credit {
                HStack(alignment: .bottom) {
                    Text("Credit: ")
                        .foregroundStyle(.secondary)
                    Text(String(credit))
                }
            }
            if let code = lecture.course?.lessonCode {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .bold()
            }
        }
        .font(.caption)
    }

    @ViewBuilder
    var buildingImageSection: some View {
        if let url = buildingImageURL {
            AsyncImage(url: url) { image in
                image
                    .resizable()
                    .scaledToFit()
            } placeholder: {
                ProgressView()
            }
            .frame(maxWidth: .infinity, maxHeight: 400)
            .padding(5)
        }
    }
}

struct LectureSheetModifier: ViewModifier {
    @Environment(\.locale) private var locale
    var lecture: Lecture

    @State var showPopUp: Bool = false

    func body(content: Content) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            showPopUp = true
        } label: {
            content.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("curriculum.lecture")
        .accessibilityLabel(Text(verbatim: lecture.spokenSummary(locale: locale)))
        .sheet(isPresented: $showPopUp) {
            LectureSheetView(lecture: lecture)
        }
    }
}

extension View {
    func lectureSheet(lecture: Lecture) -> some View {
        modifier(LectureSheetModifier(lecture: lecture))
    }
}
