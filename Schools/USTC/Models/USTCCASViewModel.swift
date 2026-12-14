//
//  USTC+CASViewModel.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/8/18.
//

import Foundation
import SwiftUI

@MainActor
class UstcCasViewModel: ObservableObject {
    static let shared = UstcCasViewModel()

    @LoginClient(.ustcCAS) var casClient: USTCCASClient

    @AppStorage("appShouldPresentDemo", store: .appGroup) var appShouldPresentDemo: Bool = false

    @Published public var inputUsername: String = ""
    @Published public var inputPassword: String = ""

    init() {
        let login = AppSecureStorage.shared.universityLogin()
        inputUsername = login.username
        inputPassword = login.password
    }

    func checkAndLogin() async throws -> Bool {
        if inputUsername.isEmpty || inputPassword.isEmpty {
            return false
        }

        try Task.checkCancellation()
        let isDemo = inputUsername == Constants.demoUserName && inputPassword == Constants.demoPassword
        if !isDemo {
            try AppSecureStorage.shared.saveUniversityLogin(username: inputUsername, password: inputPassword)
        }
        casClient.cancelLogin()
        // In-flight reads and cached service logins belong to the previous account.
        BlackboardHomeworkRefresh.shared.invalidate()
        USTCCurriculumRefresh.shared.invalidate()
        USTCScoreRefresh.shared.invalidate()
        USTCExtraCourseOwner.forgetSession(in: .standard)
        _casClient.clearLoginStatus()
        LoginClient(USTCAASClient.ustcAAS).clearLoginStatus()
        LoginClient(USTCBlackboardClient.ustcBlackboard).clearLoginStatus()
        appShouldPresentDemo = isDemo
        if isDemo { return true }

        return try await casClient.startLogin()
    }
}
