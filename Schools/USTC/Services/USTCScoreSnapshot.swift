import CoreFoundation
import Foundation
import LifeClientCore

/// The scalar parser intentionally tolerates absent fields. A replacement
/// needs stronger evidence that the server sent the entire grade sheet.
struct USTCScoreSnapshot {
    let report: USTCScoreReport
    let confirmedTerms: Set<String>?

    init(_ data: Data) throws {
        report = try USTCAcademic.parseScores(data)
        confirmedTerms = Self.confirmedTerms(in: data, report: report)
    }

    private typealias Object = [String: Any]

    private static func isUnflagged(_ object: Object) -> Bool {
        object["error"] == nil && object["errors"] == nil
            && (object["partial"] == nil || object["partial"] as? Bool == false)
            && (object["hasMore"] == nil || object["hasMore"] as? Bool == false)
            && (object["complete"] == nil || object["complete"] as? Bool == true)
    }

    private static func isCompleteEnvelope(_ object: Object) -> Bool {
        guard isUnflagged(object), object["success"] == nil || object["success"] as? Bool == true else { return false }
        if let status = object["status"] {
            let label = String(describing: status).lowercased()
            if (Int(label) ?? 0) >= 400 || ["206", "partial", "incomplete", "error", "failed", "failure"].contains(label) {
                return false
            }
        }
        return true
    }

    private static func termID(_ value: Any?) -> String? {
        if let text = value as? String, let id = Int32(text), id > 0, String(id) == text { return text }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let id = Int32(exactly: number), id > 0 else { return nil }
        return String(id)
    }

    private static func hasGradeFields(_ row: Object) -> Bool {
        guard isUnflagged(row),
              let name = row["courseNameCh"] as? String,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              row["gp"] != nil || row["scoreCh"] != nil else { return false }
        for key in ["gp", "credits", "scoreCh"] {
            guard let value = row[key], !(value is NSNull), !(value is String) else { continue }
            guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
        }
        return true
    }

    private static func confirmedTerms(in data: Data, report: USTCScoreReport) -> Set<String>? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? Object,
              isCompleteEnvelope(root), let semesters = root["semesters"] as? [Object] else { return nil }
        for key in ["overview", "stdGradeRank"] {
            if let value = root[key], !(value is NSNull) {
                guard let fields = value as? Object, isCompleteEnvelope(fields) else { return nil }
                // A summary with earned credits or a rank contradicts a
                // response purporting to clear every row.
                if report.entries.isEmpty {
                    for field in ["gpa", "majorRank", "passedCredits", "notPassedCredits"] {
                        guard let value = fields[field], !(value is NSNull) else { continue }
                        guard Double(String(describing: value)) == 0 else { return nil }
                    }
                }
            }
        }
        let entries = report.entries

        var terms = Set<String>()
        var codes = Set<String>()
        var index = 0
        for semester in semesters {
            guard isCompleteEnvelope(semester), let rows = semester["scores"] as? [Object] else { return nil }
            var term: String?
            if let raw = semester["id"] {
                guard let id = termID(raw) else { return nil }
                term = id
            }
            if let metadata = semester["semester"] {
                guard let fields = metadata as? Object, isCompleteEnvelope(fields) else { return nil }
                if let raw = fields["id"] {
                    guard let id = termID(raw), term == nil || id == term else { return nil }
                    term = id
                }
            }
            // Core preserves the response order. SwiftData requires a unique
            // lesson code, so no two returned rows may collapse into one.
            for row in rows {
                guard hasGradeFields(row), index < entries.count,
                      let id = termID(row["semesterAssoc"]), id == entries[index].semesterID,
                      term == nil || id == term,
                      let code = row["lessonCode"] as? String, code == entries[index].lessonCode,
                      !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      codes.insert(code).inserted, entries[index].credits.isFinite,
                      entries[index].gradePoint?.isFinite != false else { return nil }
                term = id
                index += 1
            }
            // An explicitly identified term with no scores can remove that
            // term's old entries. An unidentifiable empty row cannot.
            guard let term, terms.insert(term).inserted else { return nil }
        }
        guard index == entries.count else { return nil }
        return terms
    }
}
