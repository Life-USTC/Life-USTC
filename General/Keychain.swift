//
//  Keychain.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/7/23.
//

import Foundation
import KeychainAccess

@MainActor
final class AppSecureStorage {
    static let shared = AppSecureStorage()

    struct SaveFailure: LocalizedError {
        var errorDescription: String? {
            NSLocalizedString("Couldn’t save your sign-in details securely. Try again.", comment: "")
        }
    }

    private enum Key {
        static let username = "passportUsername"
        static let password = "passportPassword"
        static let pending = "passportSaveInProgress"
    }

    private let read: (String) throws -> String?
    private let write: (String, String?) throws -> Void
    private var accessing = false

    private convenience init() {
        let keychain = Keychain(
            service: "dev.tiankaima.Life-USTC",
            accessGroup: "group.dev.tiankaima.Life-USTC"
        )
        self.init(read: { try keychain.getString($0) }) { key, value in
            if let value {
                try keychain.set(value, key: key)
            } else {
                try keychain.remove(key)
            }
        }
    }

    init(read: @escaping (String) throws -> String?, write: @escaping (String, String?) throws -> Void) {
        self.read = read
        self.write = write
    }

    func universityLogin() -> (username: String, password: String) {
        guard !accessing else { return ("", "") }
        accessing = true
        defer { accessing = false }

        do {
            guard try read(Key.pending) == nil else { return ("", "") }
            return ((try? read(Key.username)) ?? "", (try? read(Key.password)) ?? "")
        } catch {
            return ("", "")
        }
    }

    func saveUniversityLogin(username: String, password: String) throws {
        guard !accessing, !username.isEmpty, !password.isEmpty else { throw SaveFailure() }
        accessing = true
        defer { accessing = false }

        // A process can exit between the two Keychain writes. Block autofill
        // until an explicit save has written both fields, including on retry.
        do {
            try write(Key.pending, "1")
            try write(Key.username, username)
            try write(Key.password, password)
            try write(Key.pending, nil)
        } catch {
            throw SaveFailure()
        }
    }
}
