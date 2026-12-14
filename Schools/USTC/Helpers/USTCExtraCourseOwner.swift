import CryptoKit
import Foundation
import SwiftData

/// Only an unchanged, extra-only local copy can be removed by the picker.
/// A receipt never adopts an older course or a different sign-in's copy.
@MainActor
struct USTCExtraCourseOwner {
    private static let accountKey = "dev.tiankaima.Life-USTC.localCourseSession"
    private static let receiptKey = "dev.tiankaima.Life-USTC.extraCourse.v1"

    let session: UUID
    let studentType: USTCStudentType
    let studentID: String?

    static func session(in defaults: UserDefaults) -> UUID {
        if let value = defaults.string(forKey: accountKey), let token = UUID(uuidString: value) {
            return token
        }
        let token = UUID()
        defaults.set(token.uuidString, forKey: accountKey)
        return token
    }

    static func forgetSession(in defaults: UserDefaults) {
        defaults.removeObject(forKey: accountKey)
    }

    func record(_ course: Course) {
        guard course.additionalInfo.isEmpty, let signature = signature(of: course) else { return }
        course.additionalInfo = [Self.receiptKey: signature]
    }

    func owns(_ course: Course) -> Bool {
        guard course.additionalInfo.count == 1, let saved = course.additionalInfo[Self.receiptKey] else { return false }
        return saved == signature(of: course)
    }

    private func signature(of course: Course) -> String? {
        guard let semester = course.semester else { return nil }
        let encoder = JSONEncoder()
        let fields: [String?] = [
            session.uuidString, studentType.rawValue, studentID, semester.jw_id, String(course.jw_id),
            course.name, course.courseCode, course.lessonCode, course.teacherName, course.detailText,
            String(course.credit.bitPattern), course.dateTimePlacePersonText,
        ]
        guard let header = try? encoder.encode(fields) else { return nil }
        var rows: [Data] = []
        for lecture in course.lectures {
            guard lecture.course === course, lecture.additionalInfo.isEmpty else { return nil }
            let values: [String?] = [
                String(lecture.startDate.timeIntervalSinceReferenceDate.bitPattern),
                String(lecture.endDate.timeIntervalSinceReferenceDate.bitPattern),
                lecture.name, lecture.location, lecture.teacherName, String(lecture.periods.bitPattern),
                lecture.startIndex.map(String.init), lecture.endIndex.map(String.init),
            ]
            guard let data = try? encoder.encode(values) else { return nil }
            rows.append(data)
        }
        // SwiftData is free to change the order of a to-many relationship.
        var digest = SHA256()
        digest.update(data: header)
        for row in rows.sorted(by: { $0.lexicographicallyPrecedes($1) }) { digest.update(data: row) }
        return Data(digest.finalize()).base64EncodedString()
    }

    func removeDeselected(
        keeping confirmed: [String: Set<Int>], in writer: ModelContext,
        save: (ModelContext) throws -> Void = { try $0.save() }
    ) throws {
        guard !confirmed.isEmpty else { return }
        let removed = try writer.fetch(FetchDescriptor<Course>()).filter { course in
            guard let term = course.semester?.jw_id, let keep = confirmed[term] else { return false }
            return !keep.contains(course.jw_id) && owns(course)
        }
        guard !removed.isEmpty else { return }
        do {
            for course in removed { writer.delete(course) }
            try Task.checkCancellation()
            try save(writer)
        } catch {
            writer.rollback()
            throw error
        }
    }
}
