//
//  CASLoginView.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2022/12/17.
//

import SwiftUI

extension View {
    fileprivate func customizeShape() -> some View {
        frame(width: 80, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .shadow(radius: 4)
    }
}

/// A tap and the one-second timer can acknowledge the same login.
struct LoginConfirmation {
    private(set) var id: UUID?

    mutating func begin() -> UUID? {
        guard id == nil else { return nil }
        let id = UUID()
        self.id = id
        return id
    }

    mutating func finish(_ id: UUID) -> Bool {
        guard self.id == id else { return false }
        self.id = nil
        return true
    }

    mutating func leave(presentingLoginBrowser: Bool) {
        // The university's full-screen browser can temporarily cover the form.
        if !presentingLoginBrowser { id = nil }
    }
}

struct USTCCASLoginView: View {
    @AppStorage("ustcStudentType", store: .appGroup) var ustcStudentType: USTCStudentType = .graduate
    @LoginClient(.ustcCAS) var ustcCasClient: USTCCASClient

    @State var presenterInjected = true
    @StateObject var ustcCASViewModel = UstcCasViewModel.shared
    @State var showFailedAlert = false
    @State var showSuccessAlert = false
    @State private var confirmation = LoginConfirmation()
    @State private var loginTask: Task<Void, Never>?
    @State var failedMessage: LocalizedStringKey = "Double check your username and password"
    enum Field: Int, Hashable {
        case username
        case password
        case studentType
    }
    @FocusState var focusField: Field?

    var title: LocalizedStringKey? = "CAS Settings"
    var onSuccess: (() -> Void)? = nil

    var body: some View {
        VStack {
            HStack(spacing: 50) {
                Image("Icon")
                    .resizable()
                    .customizeShape()
                Image(systemName: "link")
                    .resizable()
                    .frame(width: 33, height: 33)
                Image(systemName: "person.crop.square.filled.and.at.rectangle")
                    .resizable()
                    .foregroundColor(.init(hex: "#004075"))
                    .frame(width: 40, height: 30)
                    .background {
                        Color.white
                            .customizeShape()
                    }
            }
            .padding(.vertical, 30)

            Text("casHint")
                .font(.system(.caption, design: .rounded, weight: .bold))
                .foregroundColor(.gray)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 10)
                .padding(.bottom, 30)

            VStack(spacing: 20) {
                HStack(alignment: .center) {
                    Text("Username:")
                        .font(.system(.body, design: .monospaced, weight: .bold))
                    Spacer()
                    VStack {
                        TextField(
                            "Username",
                            text: $ustcCASViewModel.inputUsername
                        )
                        .accessibilityIdentifier("login_username_field")
                        .focused($focusField, equals: .username)
                        .onSubmit {
                            DispatchQueue.main.asyncAfter(
                                deadline: .now() + 0.1
                            ) {
                                focusField = .password
                            }
                        }
                        .submitLabel(.next)
                        .autocorrectionDisabled(true)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.asciiCapable)
                        Divider()
                    }
                    .frame(width: 200)
                }
                HStack(alignment: .center) {
                    Text("Password:")
                        .font(.system(.body, design: .monospaced, weight: .bold))
                    Spacer()
                    VStack {
                        SecureField(
                            "Password",
                            text: $ustcCASViewModel.inputPassword
                        )
                        .accessibilityIdentifier("login_password_field")
                        .focused($focusField, equals: .password)
                        .onSubmit {
                            focusField = .studentType
                        }
                        .submitLabel(.next)
                        Divider()
                    }
                    .frame(width: 200)
                }

                HStack(alignment: .center) {
                    Text("Type:")
                        .font(.system(.body, design: .monospaced, weight: .bold))
                    Spacer()
                    Picker(selection: $ustcStudentType, label: Text("Student Type")) {
                        Text("Undergraduate")
                            .tag(USTCStudentType.undergraduate)
                        Text("Graduate")
                            .tag(USTCStudentType.graduate)
                    }
                    .focused($focusField, equals: .studentType)
                    .submitLabel(.done)
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }
            }

            Spacer()

            Button {
                checkAndLogin()
            } label: {
                Text("Check & Login")
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background {
                        RoundedRectangle(cornerRadius: 25)
                            .fill(Color.accentColor)
                    }
            }
            .accessibilityIdentifier("login_submit_button")
            .keyboardShortcut(.defaultAction)
            .disabled(confirmation.id != nil)
        }
        .padding(.horizontal, 30)
        .alert(
            "Login Failed",
            isPresented: $showFailedAlert,
            actions: {},
            message: {
                Text(failedMessage)
            }
        )
        .alert(
            "Login Success",
            isPresented: $showSuccessAlert,
            presenting: confirmation.id,
            actions: { id in
                Button("OK") {
                    finishLogin(id)
                }
            },
            message: { _ in
                Text("You're good to go")
            }
        )
        .onDisappear {
            confirmation.leave(presentingLoginBrowser: ustcCasClient.loginWebViewController != nil)
            guard confirmation.id == nil else { return }
            loginTask?.cancel()
            loginTask = nil
            showSuccessAlert = false
            showFailedAlert = false
        }
        .if(title != nil) { view in
            view.navigationTitle(title!)
        }
        .toolbar(.hidden, for: .tabBar)
    }

    private func finishLogin(_ id: UUID) {
        guard confirmation.finish(id) else { return }
        showSuccessAlert = false
        onSuccess?()
    }

    func checkAndLogin() {
        guard let id = confirmation.begin() else { return }
        focusField = nil

        loginTask = Task {
            defer { if !Task.isCancelled { loginTask = nil } }
            do {
                let result = try await ustcCASViewModel.checkAndLogin()
                guard !Task.isCancelled else { return }
                if result {
                    guard confirmation.id == id else { return }
                    showSuccessAlert = true

                    DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(1)) {
                        finishLogin(id)
                    }
                    return
                }

                guard confirmation.finish(id) else { return }
                failedMessage = "Double check your username and password"
                showFailedAlert = true
            } catch is CancellationError {
                _ = confirmation.finish(id)
            } catch {
                guard !Task.isCancelled, confirmation.finish(id) else { return }
                failedMessage = LocalizedStringKey(error.localizedDescription)
                showFailedAlert = true
            }
        }
    }
}
