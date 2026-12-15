import CryptoKit
import Foundation

enum CalendarExportError: Error {
    case accessDenied, empty, inProgress, notWritable, accountUnavailable
}

enum CalendarExport: String {
    case curriculum, exams

    /// The owner persists across launches. The revision only guards this attempt.
    struct Session: Equatable {
        fileprivate let owner: String
        private let revision: UUID

        init?(revision: UUID, demo: Bool, server: URL?, userID: String?) {
            self.revision = revision
            if demo {
                owner = "demo"
            } else if let server {
                guard let userID, !userID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return nil
                }
                // Keep raw account identifiers and custom server URLs out of preferences.
                let identity = Data("\(server.absoluteString)\0\(userID)".utf8)
                owner = "account." + Data(SHA256.hash(data: identity)).base64EncodedString()
            } else {
                owner = "local"
            }
        }
    }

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

    @MainActor private static var saving = false

    private func key(for session: Session) -> String {
        "calendarExport.v1.\(rawValue).\(session.owner)"
    }

    func receipt(for session: Session, in defaults: UserDefaults) -> Receipt? {
        guard let saved = defaults.dictionary(forKey: key(for: session)),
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
        session: () -> Session?,
        authorize: () async throws -> Bool,
        prepare: () async -> Void = {},
        commit: (Receipt?) throws -> Receipt
    ) async throws {
        guard !Self.saving else { throw CalendarExportError.inProgress }
        guard itemCount > 0 else { throw CalendarExportError.empty }
        guard let initial = session() else { throw CalendarExportError.accountUnavailable }
        Self.saving = true
        defer { Self.saving = false }

        try Task.checkCancellation()
        guard try await authorize() else { throw CalendarExportError.accessDenied }
        try Task.checkCancellation()
        guard session() == initial else { throw CalendarExportError.accountUnavailable }
        await prepare()
        try Task.checkCancellation()
        guard session() == initial else { throw CalendarExportError.accountUnavailable }

        // Keep the final check, EventKit commit and receipt update on the same actor turn.
        let saved = try commit(receipt(for: initial, in: defaults))
        defaults.set(["calendar": saved.calendarID, "items": Array(saved.itemIDs)], forKey: key(for: initial))
    }
}
