import SwiftData
import SwiftUI
import WidgetKit

struct CurriculumNextWidget: Widget {
    let kind = CurriculumWidgetKind.next.rawValue

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CurriculumProvider()) { entry in
            CurriculumWidgetEntryView(entry: entry, kind: .next)
                .modelContainer(SwiftDataStack.modelContainer)
        }
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .configurationDisplayName("Next Lecture")
        .description("Show the next upcoming lecture")
    }
}
