//
//  FeaturePreviewView.swift
//  Life@USTC
//
//  Created by Ode on 2023/9/17.
//

import SwiftUI

struct FeatureLabelStyle: LabelStyle {
    static func columns(for size: DynamicTypeSize) -> [GridItem] {
        let count = size.isAccessibilitySize ? 1 : (size >= .xxLarge ? 3 : 4)
        return Array(repeating: GridItem(.flexible(), alignment: .top), count: count)
    }

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .center, spacing: 0) {
            configuration.icon
                .foregroundColor(Color.accentColor)
                .font(.title)
                .symbolRenderingMode(.hierarchical)
                .frame(minHeight: 44)
            configuration.title
                .foregroundColor(.primary)
                .font(.caption)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

struct FeaturePreview: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var features: [FeatureWithView] = [
        .init(
            image: "book",
            title: "Curriculum",
            subTitle: "",
            destinationView: { CurriculumDetailView() }
        ),
        .init(
            image: "calendar.badge.clock",
            title: "Exam",
            subTitle: "",
            destinationView: { ExamDetailView() }
        ),
        .init(
            image: "graduationcap",
            title: "Score",
            subTitle: "",
            destinationView: { ScoreDetailView() }
        ),
        .init(
            image: "bus",
            title: "Bus Timetable",
            subTitle: "",
            destinationView: { USTCBusView() }
        ),
        .init(
            image: "figure.run",
            title: "Second Classroom",
            subTitle: "",
            destinationView: { YoungCommunityView() }
        ),
    ]
    var body: some View {
        LazyVGrid(columns: FeatureLabelStyle.columns(for: typeSize), spacing: 12) {
            ForEach(features) { feature in
                NavigationLink {
                    AnyView(feature.destinationView())
                } label: {
                    Label(LocalizedStringKey(feature.title), systemImage: feature.image)
                        .labelStyle(FeatureLabelStyle())
                }
            }
        }
    }
}
