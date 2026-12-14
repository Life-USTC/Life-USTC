//
//  UstcCAS.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2022/12/17.
//

import LifeClientCore
import SwiftUI
import UIKit
import WebKit

class USTCCASClient: LoginClientProtocol {
    static let shared = USTCCASClient()

    private let attempt = USTCCASLoginAttempt()
    @MainActor private(set) var loginWebViewController: UIViewController?
    @MainActor private var hiddenHostingController: UIHostingController<Browser>?
    @MainActor private var hiddenHostView: UIView?

    override func login() async throws -> Bool {
        try await startLogin()
    }

    @MainActor
    func startLogin() async throws -> Bool {
        try await attempt.start(
            background: startBackgroundLogin,
            present: presentLoginWebView,
            close: closeBrowsers
        )
    }

    @MainActor
    func cancelLogin() {
        attempt.cancel()
    }

    @MainActor
    func isCurrentLogin(_ id: UUID) -> Bool { attempt.id == id }

    @MainActor
    func loginSuccess(_ id: UUID) {
        attempt.finish(id, with: .success(true))
    }

    @MainActor
    private func presentLoginWebView(_ id: UUID) -> Bool {
        let hosting = UIHostingController(
            rootView: Browser(
                useReeed: false,
                prepared: true,
                reeedMode: .never,
                url: USTCCAS.loginURL,
                title: LocalizedStringKey("CAS Login"),
                loginAttempt: id
            )
        )

        let dismissButton = UIBarButtonItem(
            image: UIImage(systemName: "xmark"),
            primaryAction: UIAction { [weak self] _ in
                self?.attempt.finish(id, with: .failure(CancellationError()))
            }
        )
        dismissButton.accessibilityLabel = NSLocalizedString("Cancel", comment: "")
        hosting.navigationItem.leftBarButtonItem = dismissButton

        let navigationController = UINavigationController(rootViewController: hosting)
        navigationController.modalPresentationStyle = .fullScreen

        guard var topController = window?.rootViewController else { return false }
        while let presented = topController.presentedViewController { topController = presented }
        if let nav = topController as? UINavigationController { topController = nav.visibleViewController ?? nav }
        if let tab = topController as? UITabBarController { topController = tab.selectedViewController ?? tab }

        guard topController.viewIfLoaded?.window != nil, !topController.isBeingDismissed else { return false }
        loginWebViewController = navigationController
        topController.present(navigationController, animated: true)
        guard navigationController.presentingViewController != nil else { return false }

        // The browser can complete with a different university account. Keep
        // only service logins that still depend on this chooser.
        USTCExtraCourseOwner.forgetSession(in: .standard)
        let awaitingAAS = LoginClient(USTCAASClient.ustcAAS).clearLoginStatus(preservingCASWait: true)
        let awaitingBlackboard = LoginClient(USTCBlackboardClient.ustcBlackboard).clearLoginStatus(preservingCASWait: true)
        USTCScoreRefresh.shared.invalidate(preservingCASWait: awaitingAAS)
        BlackboardHomeworkRefresh.shared.invalidate(preservingCASWait: awaitingBlackboard)
        return true
    }

    @MainActor
    private var window: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
    }

    @MainActor
    private func startBackgroundLogin(_ id: UUID) {
        guard let window else { return }

        let browser = Browser(
            useReeed: false,
            prepared: true,
            reeedMode: .never,
            url: USTCCAS.loginURL,
            title: LocalizedStringKey("CAS Login"),
            loginAttempt: id
        )
        let hosting = UIHostingController(rootView: browser)
        hosting.view.isUserInteractionEnabled = false
        hosting.view.alpha = 0.001
        hosting.view.frame = CGRect(x: 0, y: 0, width: 1, height: 1)

        let host = UIView(frame: hosting.view.frame)
        host.isUserInteractionEnabled = false
        host.alpha = 0.001
        window.addSubview(host)
        host.addSubview(hosting.view)
        hiddenHostingController = hosting
        hiddenHostView = host
    }

    @MainActor
    private func closeBrowsers() {
        loginWebViewController?.dismiss(animated: true)
        loginWebViewController = nil
        hiddenHostingController?.view.removeFromSuperview()
        hiddenHostingController = nil
        hiddenHostView?.removeFromSuperview()
        hiddenHostView = nil
    }
}

extension LoginClientProtocol {
    static let ustcCAS = USTCCASClient.shared
}

extension URL {
    func ustcCASLoginMarkup() -> URL {
        USTCCAS.legacyServiceLoginURL(for: self)
    }
}
