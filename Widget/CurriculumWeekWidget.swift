import SwiftData
import SwiftUI
import WidgetKit

struct CurriculumWeekWidget: Widget {
    let kind = CurriculumWidgetKind.week.rawValue

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CurriculumProvider()) { entry in
            CurriculumWidgetEntryView(entry: entry, kind: .week)
                .modelContainer(SwiftDataStack.modelContainer)
        }
        .supportedFamilies([.systemExtraLarge])
        .configurationDisplayName("Curriculum")
        .description("Show this week's curriculum")
    }
}
