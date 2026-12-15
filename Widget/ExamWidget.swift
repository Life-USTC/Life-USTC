//
//  ExamWidget.swift
//  ExamWidget
//
//  Created by TiankaiMa on 2023/1/22.
//

import SwiftData
import SwiftUI
import WidgetKit

struct ExamProvider: TimelineProvider {
    func placeholder(in _: Context) -> ExamEntry {
        ExamEntry(date: .now)
    }

    func getSnapshot(in _: Context, completion: @escaping (ExamEntry) -> Void) {
        completion(ExamEntry(date: .now))
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<ExamEntry>) -> Void) {
        Task { @MainActor in
            let now = Date()
            do {
                let exams = try SwiftDataStack.modelContext.fetch(FetchDescriptor<Exam>())
                let changes = exams.flatMap { [$0.publishedStart, $0.publishedEnd].compactMap { $0 } }
                let entries = CampusTimeRange.widgetDates(at: now, changes: changes).map(ExamEntry.init)
                completion(Timeline(entries: entries, policy: .atEnd))
            } catch {
                // Retry a failed read instead of waiting for the next campus day.
                completion(Timeline(entries: [ExamEntry(date: now)], policy: .after(now.addingTimeInterval(900))))
            }
        }
    }
}

struct ExamEntry: TimelineEntry {
    let date: Date
}

struct ExamWidgetEntryView: View {
    @Environment(\.widgetFamily) var widgetFamily
    let entry: ExamProvider.Entry

    @AppStorage(ExamOrder.preferenceKey, store: .appGroup) private var showLast: [String] = []
    @Query private var allExams: [Exam]

    var exams: [Exam] {
        allExams.staged(showFinishedExams: false, at: entry.date, showLast: showLast)
    }

    var body: some View {
        ExamListWidget(
            exams: exams,
            date: entry.date,
            numberToShow: widgetFamily == .systemMedium ? 2 : 6
        )
        .padding(3)
        .widgetBackground(Color.clear)
    }
}

struct ExamWidget: Widget {
    let kind = ExamWidgetKind.list

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ExamProvider()) { entry in
            ExamWidgetEntryView(entry: entry)
                .modelContainer(SwiftDataStack.modelContainer)
        }
        .supportedFamilies([
            .systemMedium,
            .systemLarge,
        ])
        .configurationDisplayName("Exams")
        .description("Show upcoming exams")
    }
}
