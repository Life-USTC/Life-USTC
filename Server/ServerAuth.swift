//
//  ServerAuth.swift
//  Life@USTC
//
//  Created on 2026/4/17.
//

import AuthenticationServices
import Foundation
import LifeClientCore
import SwiftUI

private let logger = AppLogger.logger(for: "ServerAuth")

// MARK: - OAuth2 PKCE Authentication

/// Handles OAuth2 PKCE authentication against the Life@USTC server.
final class ServerAuth: NSObject, ASWebAuthenticationPresentationContextProviding,
    @unchecked Sendable
{
    static let shared = ServerAuth()

    nonisolated static let clientID = "life-ustc-ios"
    static let redirectURI = "dev.tiankaima.life-ustc://auth/callback"
    static let callbackScheme = "dev.tiankaima.life-ustc"
    static let scopes = [
        "openid", "profile", "email", "offline_access",
        "account.profile:read",
        "account.client-activity:read",
        "workspace.subscription:read", "workspace.subscription:write",
        "workspace.todo:read", "workspace.todo:write",
        "workspace.overview:read",
        "workspace.homework:read", "workspace.homework:write",
        "workspace.exam:read", "workspace.calendar-feed:read",
        "workspace.young-subscription:read", "workspace.young-subscription:write",
        "workspace.young-notification:read", "workspace.young-notification:write",
        "workspace.calendar:read",
        "community.comment:read", "community.comment:write",
        "community.section-homework:read", "community.section-homework:write",
        "community.description:read", "community.description:write",
        "workspace.upload:read", "workspace.upload:write",
        "workspace.link-pin:read",
        "workspace.link-pin:write",
        "workspace.bus-preferences:read",
        "workspace.bus-preferences:write",
    ]

    /// Always read the current client — don't cache, since backend can change.
    private var client: ServerClient { ServerClient.shared }
    @MainActor private var authenticationSession: ASWebAuthenticationSession?

    // MARK: - ASWebAuthenticationPresentationContextProviding

    func presentationAnchor(
        for session: ASWebAuthenticationSession
    ) -> ASPresentationAnchor {
        ASPresentationAnchor()
    }

    // MARK: - Login

    @MainActor
    func login() async throws {
        guard authenticationSession == nil else { return }
        let client = self.client
        let authorization = client.authorizationContext
        let codeVerifier = try ClientCoreServer.oauthVerifier()
        let codeChallenge = Self.generateCodeChallenge(from: codeVerifier)
        let state = try ClientCoreServer.oauthVerifier()
        let authURL = try ClientCoreServer.oauthAuthorizationURL(
            baseURL: authorization.baseURL, clientID: Self.clientID, redirectURI: Self.redirectURI,
            state: state, challenge: codeChallenge, scope: Self.scopes.joined(separator: " ")
        )
        logger.info("Starting OAuth2 PKCE flow → \(authURL.host() ?? "")")

        defer { authenticationSession = nil }
        let code = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<String, Error>) in

            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: Self.callbackScheme
            ) { callbackURL, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                do {
                    let code = try Self.authorizationCode(from: callbackURL, expectedState: state)
                    continuation.resume(returning: code)
                } catch {
                    continuation.resume(throwing: error)
                }
            }

            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            authenticationSession = session
            if !session.start() {
                continuation.resume(throwing: ServerError.notAuthenticated)
            }
        }

        logger.info("Got authorization code, exchanging for tokens")
        try await exchangeCodeForTokens(
            code: code, codeVerifier: codeVerifier, client: client, expectedRevision: authorization.revision
        )
    }

    // MARK: - Logout

    func logout() {
        logger.info("Logging out, clearing tokens")
        client.clearTokens()
    }

    // MARK: - Token Exchange

    private func exchangeCodeForTokens(
        code: String, codeVerifier: String, client: ServerClient,
        expectedRevision: UUID
    ) async throws {
        let response = try await client.postOAuthForm([
            "grant_type": ["authorization_code"],
            "code": [code],
            "redirect_uri": [Self.redirectURI],
            "client_id": [Self.clientID],
            "code_verifier": [codeVerifier],
        ], expectedRevision: expectedRevision)
        guard response.statusCode == 200 else {
            logger.error(
                "Token exchange failed (\(response.statusCode))"
            )
            throw ServerError.notAuthenticated
        }

        let decoder = JSONDecoder()
        let tokenResponse = try decoder.decode(
            OAuthTokenResponse.self, from: response.body
        )
        try client.acceptAuthorization(tokenResponse, expectedRevision: expectedRevision)
        logger.info(
            "Token exchange succeeded (has refresh: \(tokenResponse.refreshToken != nil))"
        )
    }

    // MARK: - PKCE Helpers

    static func authorizationCode(from callbackURL: URL?, expectedState: String) throws -> String {
        guard let callbackURL else { throw ServerError.notAuthenticated }
        do {
            return try ClientCoreServer.oauthCode(from: callbackURL, redirectURI: redirectURI, expectedState: expectedState)
        } catch {
            throw ServerError.notAuthenticated
        }
    }

    static func generateCodeChallenge(from verifier: String) -> String {
        ClientCoreServer.oauthChallenge(for: verifier)
    }
}
