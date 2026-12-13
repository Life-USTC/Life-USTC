//
//  ExamNextWidget.swift
//  Widget
//
//  Created by Tiankai Ma on 2026/1/12.
//

import SwiftData
import SwiftUI
import WidgetKit

struct ExamNextWidgetEntryView: View {
    let entry: ExamProvider.Entry

    @AppStorage(ExamOrder.preferenceKey, store: .appGroup) private var showLast: [String] = []
    @Query private var allExams: [Exam]

    var exam: Exam? {
        allExams.staged(showFinishedExams: false, at: entry.date, showLast: showLast).first
    }

    var body: some View {
        ExamDayWidget(exam: exam, date: entry.date)
            .padding(3)
            .widgetBackground(Color.clear)
    }
}

struct ExamNextWidget: Widget {
    let kind = ExamWidgetKind.next

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ExamProvider()) { entry in
            ExamNextWidgetEntryView(entry: entry)
                .modelContainer(SwiftDataStack.modelContainer)
        }
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
        ])
        .configurationDisplayName(LocalizedStringKey("Next Exam"))
        .description(LocalizedStringKey("Show the next upcoming exam"))
    }
}
