//
//  Keychain.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/7/23.
//

import KeychainAccess
import SwiftUI

@propertyWrapper struct AppSecureStorage: DynamicProperty {
    private let read: () throws -> String?
    private let write: (String) -> Void

    var wrappedValue: String {
        // A temporary read failure must not clear the saved value or prevent manual entry.
        get { (try? read()) ?? "" }
        nonmutating set { write(newValue) }
    }

    init(_ key: String) {
        let keychain = Keychain(
            service: "dev.tiankaima.Life-USTC",
            accessGroup: "group.dev.tiankaima.Life-USTC"
        )
        self.init(read: { try keychain.getString(key) }, write: { keychain[key] = $0 })
    }

    init(read: @escaping () throws -> String?, write: @escaping (String) -> Void) {
        self.read = read
        self.write = write
    }
}
