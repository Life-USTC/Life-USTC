import Foundation
import SwiftData

/// The timetable and exams share one store. A partial refresh cannot establish
/// the origin of rows that were already there.
@Model
final class LocalLearningReceipt {
    /// Only a confirmed session can restore private rows. A mixed snapshot
    /// has neither a session nor a public-only origin.
    var session: UUID?
    private var publicTermsOnly: Bool

    init(session: UUID?, publicTermsOnly: Bool = false) {
        self.session = session
        self.publicTermsOnly = publicTermsOnly
    }

    /// Outside an active term, a graduate can load dates without signing in.
    @MainActor
    static func recordPublicTerms(in context: ModelContext) throws {
        guard try context.fetchCount(FetchDescriptor<LocalLearningReceipt>()) == 0,
              try canClaim(context, allowingTerms: false) else { return }
        context.insert(LocalLearningReceipt(session: nil, publicTermsOnly: true))
    }

    /// Called in the local writer before its first insert, in the same save.
    @MainActor
    static func beginImport(session: UUID, in context: ModelContext) throws {
        let receipts = try context.fetch(FetchDescriptor<LocalLearningReceipt>())
        if receipts.count == 1, receipts.first?.session == session { return }
        let termsOnly = receipts.count == 1 && receipts.first?.publicTermsOnly == true
        let unclaimed = try canClaim(context, allowingTerms: termsOnly)
        for receipt in receipts { context.delete(receipt) }
        context.insert(LocalLearningReceipt(session: unclaimed ? session : nil))
    }

    @MainActor
    private static func canClaim(_ context: ModelContext, allowingTerms: Bool) throws -> Bool {
        guard try context.fetchCount(FetchDescriptor<Course>()) == 0,
              try context.fetchCount(FetchDescriptor<Lecture>()) == 0,
              try context.fetchCount(FetchDescriptor<Exam>()) == 0 else { return false }
        if !allowingTerms {
            guard try context.fetchCount(FetchDescriptor<Curriculum>()) == 0,
                  try context.fetchCount(FetchDescriptor<Semester>()) == 0 else { return false }
        }
        return true
    }
}
