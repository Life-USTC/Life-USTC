//
//  LoginClient.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/8/18.
//

import Foundation
import SwiftUI

private var loginClientClearedTypeIdentifiers = Set<ObjectIdentifier>()
private let loginClientClearedQueue = DispatchQueue(
    label: "life.ustc.loginclient.clear"
)

class LoginClientProtocol {
    let state = LoginState()

    /// Return True if login success
    @MainActor
    func login() async throws -> Bool {
        assert(true)
        throw BaseError.notImplemented
    }
}

@propertyWrapper
class LoginClient<T: LoginClientProtocol> {
    var wrappedValue: T

    @AppStorage(
        "\(T.self)_lastLogined",
        store: .appGroup
    ) private var lastLogined: Date?

    init(_ wrappedValue: T) {
        self.wrappedValue = wrappedValue
        clearIfNeededOnLaunch()
    }

    func requireLogin() async throws -> Bool {
        return try await wrappedValue.state.requireLogin(
            lastLogined: { self.lastLogined },
            setLastLogined: { self.lastLogined = $0 },
            performLogin: { try await self.wrappedValue.login() }
        )
    }

    @MainActor
    @discardableResult
    func clearLoginStatus(preservingCASWait: Bool = false) -> Bool {
        lastLogined = nil
        return wrappedValue.state.invalidate(preservingCASWait: preservingCASWait)
    }

    private func clearIfNeededOnLaunch() {
        let identifier = ObjectIdentifier(T.self)
        var shouldClear = false
        loginClientClearedQueue.sync {
            if !loginClientClearedTypeIdentifiers.contains(identifier) {
                loginClientClearedTypeIdentifiers.insert(identifier)
                shouldClear = true
            }
        }
        if shouldClear {
            lastLogined = nil
        }
    }
}

@MainActor
final class LoginState {
    private(set) var session = UUID()
    private var loginTask: Task<Bool, Error>?
    private var waitingForCAS: UUID?

    nonisolated init() {}

    /// A service waiting for the account chooser has no authenticated session
    /// yet. Let that login continue, but expire any already-established one.
    @discardableResult
    func invalidate(preservingCASWait: Bool = false) -> Bool {
        if preservingCASWait, waitingForCAS == session { return true }
        // Existing callers can still receive the service's error. New callers
        // must never join an earlier account's login or reuse its result.
        session = UUID()
        loginTask = nil
        waitingForCAS = nil
        return false
    }

    func waitForCAS(_ authenticate: @MainActor () async throws -> Bool) async throws -> Bool {
        let current = session
        waitingForCAS = current
        defer {
            if waitingForCAS == current { waitingForCAS = nil }
        }
        let authenticated = try await authenticate()
        guard session == current else { throw CancellationError() }
        return authenticated
    }

    func requireLogin(
        lastLogined: () -> Date?,
        setLastLogined: @escaping (Date?) -> Void,
        performLogin: @escaping @MainActor () async throws -> Bool
    ) async throws -> Bool {
        // Fresh enough → nothing to do
        if let ts = lastLogined(),
            Date().timeIntervalSince(ts) < 5 * 60
        {
            return true
        }

        let current = session
        let task: Task<Bool, Error>
        if let loginTask {
            task = loginTask
        } else {
            task = Task {
                guard session == current else { throw CancellationError() }
                defer {
                    if session == current { loginTask = nil }
                }
                let ok = try await performLogin()
                if ok, session == current { setLastLogined(Date()) }
                return ok
            }
            loginTask = task
        }

        let ok = try await task.value
        guard session == current else { throw CancellationError() }
        return ok
    }
}
