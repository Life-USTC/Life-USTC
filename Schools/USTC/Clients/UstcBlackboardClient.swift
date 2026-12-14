//
//  USTC+Blackboard.swift
//  Life@USTC
//
//  Created by TianKai Ma on 2023/12/1.
//

import SwiftUI

/// USTC Blackboard
class USTCBlackboardClient: LoginClientProtocol {
    static let shared = USTCBlackboardClient()

    @LoginClient(.ustcCAS) var casClient: USTCCASClient
    var session: URLSession = .shared

    override func login() async throws -> Bool {
        guard try await state.waitForCAS({ try await self._casClient.requireLogin() }) else {
            throw BaseError.runtimeError("UstcCAS Not logined")
        }

        return try await USTCBlackboardService(session: session).establishSession()
    }
}

extension LoginClientProtocol {
    static var ustcBlackboard = USTCBlackboardClient.shared
}
