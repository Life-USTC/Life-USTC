//
//  ServerAccountStore.swift
//  Life@USTC
//
//  Shared observable state for server authentication and user profile.
//  Used by both the Settings inline account row and ServerAccountView.
//

import AuthenticationServices
import Foundation
import SwiftData
import SwiftUI
import WidgetKit

@Observable
final class ServerAccountStore {
    static let shared = ServerAccountStore(resetStore: .standard)
    private static let pendingResetKey = "learningCache.pendingReset"

    private(set) var user: ServerUser?
    private(set) var isLoading = false
    private(set) var error: String?
    private(set) var sessionRevision = UUID()
    private(set) var learningSyncError: String?
    private let client: ServerClient
    private let learningContext: ModelContext?
    private let isPresentingDemo: () -> Bool
    private var observedClientRevision: UUID?
    private var launchRevision: UUID?
    private let canReuseLearningData: @MainActor (Bool, UUID?, ModelContext?) throws -> Bool
    private let clearLearningData: @MainActor (ModelContext?) throws -> Void
    private let resetStore: UserDefaults?
    private var resetPending: Bool {
        didSet {
            guard oldValue != resetPending else { return }
            if resetPending {
                resetStore?.set(true, forKey: Self.pendingResetKey)
            } else {
                resetStore?.removeObject(forKey: Self.pendingResetKey)
            }
        }
    }

    var isAuthenticated: Bool {
        client.isAuthenticated
    }

    var displayName: String {
        user?.name ?? user?.username ?? user?.email ?? "User"
    }

    @MainActor
    var calendarExportSession: CalendarExport.Session? {
        let context = client.authorizationContext
        let demo = isPresentingDemo()
        // A pending notification or a failed cache reset can leave a previous owner's data on disk.
        guard demo || (observedClientRevision == context.revision && !resetPending) else { return nil }
        return CalendarExport.Session(
            revision: context.revision, demo: demo,
            server: !demo && isAuthenticated ? context.baseURL : nil, userID: user?.id
        )
    }

    init(
        client: ServerClient = .shared,
        learningContext: ModelContext? = nil,
        isPresentingDemo: @escaping () -> Bool = { SwiftDataStack.isPresentingDemo },
        resetStore: UserDefaults? = nil,
        canReuseLearningData: @escaping @MainActor (Bool, UUID?, ModelContext?) throws -> Bool = {
            try ServerDataProvider.canReuseOnLaunch(signedIn: $0, localSession: $1, context: $2)
        },
        clearLearningData: @escaping @MainActor (ModelContext?) throws -> Void = {
            try ServerDataProvider.clearCachedLearningData(context: $0)
        }
    ) {
        self.client = client
        self.learningContext = learningContext
        self.isPresentingDemo = isPresentingDemo
        self.resetStore = resetStore
        self.canReuseLearningData = canReuseLearningData
        self.resetPending = resetStore?.bool(forKey: Self.pendingResetKey) ?? false
        self.clearLearningData = clearLearningData
        launchRevision = client.sessionRevision
        observedClientRevision = client.isAuthenticated ? client.sessionRevision : nil
    }

    @MainActor
    func loadUser() async {
        onSessionChanged()
        let expectedRevision = client.sessionRevision
        guard isAuthenticated else {
            user = nil
            return
        }
        isLoading = true
        error = nil
        do {
            let loaded = try await client.fetchCurrentUser()
            guard expectedRevision == client.sessionRevision else { return }
            user = loaded
        } catch {
            guard expectedRevision == client.sessionRevision else {
                onSessionChanged()
                return
            }
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    @MainActor
    func login() async {
        isLoading = true
        error = nil
        do {
            try await ServerAuth.shared.login()
            await loadUser()
        } catch {
            if (error as NSError).code != ASWebAuthenticationSessionError.canceledLogin.rawValue {
                self.error = error.localizedDescription
            }
        }
        isLoading = false
    }

    @MainActor
    func refreshLearningData() async {
        guard isAuthenticated, !isPresentingDemo() else { return }
        let revision = client.sessionRevision
        learningSyncError = nil
        do {
            try await ServerDataProvider.refreshLearningData(client: client, context: learningContext)
            guard revision == client.sessionRevision else { return }
            resetPending = false
            WidgetCenter.shared.reloadAllTimelines()
        } catch is CancellationError {
            return
        } catch {
            guard revision == client.sessionRevision else { return }
            learningSyncError = error.localizedDescription
        }
    }

    @MainActor
    func logout() {
        client.clearTokens()
        onSessionChanged()
    }

    /// Called when backend URL changes — reset all state.
    @MainActor
    func onBackendChanged() {
        onSessionChanged()
    }

    @MainActor
    func onSessionChanged() {
        let revision = client.sessionRevision
        let isLaunch = launchRevision == revision
        launchRevision = nil
        if observedClientRevision != revision {
            observedClientRevision = revision
            sessionRevision = UUID()
            user = nil
            error = nil
            isLoading = false
            learningSyncError = nil
        } else if !isLaunch && !resetPending {
            return
        } else {
            error = nil
        }
        if learningContext != nil || client === ServerClient.shared {
            do {
                // A pending reset or a real account/backend change always wins.
                if isLaunch, !resetPending, try canReuseLearningData(
                    isAuthenticated, resetStore.flatMap { USTCLearningSession.current(in: $0) }, learningContext
                ) { return }
                resetPending = true
                try clearLearningData(learningContext)
                resetPending = false
                WidgetCenter.shared.reloadAllTimelines()
            } catch {
                // An unreadable receipt is not a confirmed owner change. Keep
                // exports blocked and retry the check before considering a reset.
                if !resetPending {
                    observedClientRevision = nil
                    launchRevision = revision
                }
                self.error = error.localizedDescription
            }
        }
    }
}
