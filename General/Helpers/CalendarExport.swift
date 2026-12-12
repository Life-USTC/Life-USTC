import Foundation

enum CalendarExportError: Error {
    case accessDenied, empty, inProgress, notWritable
}

enum CalendarExport: String {
    case curriculum, exams

    // Older versions only knew the title. A title can never establish ownership.
    struct Receipt: Equatable {
        let calendarID: String
        let itemIDs: Set<String>

        func existingItems<Item>(
            fetch: (String) -> Item?,
            calendarIDOf: (Item) -> String?
        ) -> [Item] {
            itemIDs.compactMap(fetch).filter { calendarIDOf($0) == calendarID }
        }
    }

    private var key: String { "calendarExport.v1.\(rawValue)" }

    func receipt(in defaults: UserDefaults) -> Receipt? {
        guard let saved = defaults.dictionary(forKey: key),
              let calendarID = saved["calendar"] as? String, !calendarID.isEmpty,
              let ids = saved["items"] as? [String], !ids.isEmpty, !ids.contains("") else {
            return nil
        }
        return Receipt(calendarID: calendarID, itemIDs: Set(ids))
    }

    /// Change ownership only after the destination has committed the entire batch.
    @MainActor
    func replace(
        itemCount: Int,
        in defaults: UserDefaults = .standard,
        authorize: () async throws -> Bool,
        commit: (Receipt?) async throws -> Receipt
    ) async throws {
        guard itemCount > 0 else { throw CalendarExportError.empty }
        guard try await authorize() else { throw CalendarExportError.accessDenied }
        let saved = try await commit(receipt(in: defaults))
        defaults.set(["calendar": saved.calendarID, "items": Array(saved.itemIDs)], forKey: key)
    }
}
