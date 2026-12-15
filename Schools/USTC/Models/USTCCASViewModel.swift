//
//  USTC+CASViewModel.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/8/18.
//

import Foundation
import SwiftUI

class UstcCasViewModel: ObservableObject {
    static let shared = UstcCasViewModel()

    @LoginClient(.ustcCAS) var casClient: USTCCASClient

    @AppSecureStorage("passportUsername") var username: String
    @AppSecureStorage("passportPassword") var password: String
    @AppStorage("appShouldPresentDemo", store: .appGroup) var appShouldPresentDemo: Bool = false

    @Published public var inputUsername: String = ""
    @Published public var inputPassword: String = ""

    init() {
        inputUsername = username
        inputPassword = password
    }

    @MainActor
    func checkAndLogin() async throws -> Bool {
        if inputUsername.isEmpty || inputPassword.isEmpty {
            return false
        }

        // In-flight reads and cached service logins belong to the previous account.
        BlackboardHomeworkRefresh.shared.invalidate()
        USTCCurriculumRefresh.shared.invalidate()
        USTCExtraCourseOwner.forgetSession(in: .standard)
        _casClient.clearLoginStatus()
        LoginClient(USTCAASClient.ustcAAS).clearLoginStatus()
        LoginClient(USTCBlackboardClient.ustcBlackboard).clearLoginStatus()
        if inputUsername == Constants.demoUserName && inputPassword == Constants.demoPassword {
            appShouldPresentDemo = true
            return true
        }
        appShouldPresentDemo = false

        username = inputUsername
        password = inputPassword

        return try await casClient.login(
            shouldAutoLogin: true,
            username: inputUsername,
            password: inputPassword
        )
    }
}
