import SwiftData
import SwiftUI
import WidgetKit

struct CurriculumEntry: TimelineEntry {
    let date: Date
}

struct CurriculumProvider: TimelineProvider {
    func placeholder(in _: Context) -> CurriculumEntry {
        CurriculumEntry(date: .now)
    }

    func getSnapshot(in _: Context, completion: @escaping (CurriculumEntry) -> Void) {
        completion(CurriculumEntry(date: .now))
    }

    func getTimeline(in _: Context, completion: @escaping (Timeline<CurriculumEntry>) -> Void) {
        Task { @MainActor in
            let now = Date.now
            do {
                let dates = try CurriculumWidgetKind.timelineDates(at: now, in: SwiftDataStack.modelContext)
                completion(Timeline(entries: dates.map(CurriculumEntry.init), policy: .atEnd))
            } catch {
                completion(Timeline(entries: [CurriculumEntry(date: now)], policy: .after(now.addingTimeInterval(900))))
            }
        }
    }
}

struct CurriculumWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    @Query private var lectures: [Lecture]
    private let entry: CurriculumEntry
    private let kind: CurriculumWidgetKind

    init(entry: CurriculumEntry, kind: CurriculumWidgetKind) {
        self.entry = entry
        self.kind = kind
        _lectures = Query(kind.descriptor(at: entry.date))
    }

    var body: some View {
        Group {
            switch kind {
            case .today:
                CurriculumListWidget(
                    lectures: lectures.staged(at: entry.date),
                    date: entry.date,
                    numberToShow: family == .systemLarge ? 4 : 2
                )
            case .next:
                CurriculumDayWidget(lecture: lectures.first)
            case .week:
                CurriculumChartView(
                    lectures: lectures,
                    referenceDate: entry.date,
                    behavior: .ustc,
                    now: entry.date
                )
            }
        }
        .padding(3)
        .widgetBackground(Color.clear)
    }
}

struct CurriculumWidget: Widget {
    let kind = CurriculumWidgetKind.today.rawValue

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CurriculumProvider()) { entry in
            CurriculumWidgetEntryView(entry: entry, kind: .today)
                .modelContainer(SwiftDataStack.modelContainer)
        }
        .supportedFamilies([.systemMedium, .systemLarge])
        .configurationDisplayName("Curriculum")
        .description("Show today's curriculum.")
    }
}
