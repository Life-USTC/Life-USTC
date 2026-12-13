//
//  CASLoginView.swift
//  Life@USTC (iOS)
//
//  Created by TiankaiMa on 2022/12/17.
//

import SwiftUI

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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("ustcStudentType", store: .appGroup) var ustcStudentType: USTCStudentType = .graduate
    @LoginClient(.ustcCAS) var ustcCasClient: USTCCASClient

    @StateObject var ustcCASViewModel = UstcCasViewModel.shared
    @State var showFailedAlert = false
    @State var showSuccessAlert = false
    @State private var confirmation = LoginConfirmation()
    @State private var loginTask: Task<Void, Never>?
    @State var failedMessage: LocalizedStringKey = "Double check your username and password"
    enum Field: Int, Hashable {
        case username
        case password
    }
    @FocusState var focusField: Field?

    var title: LocalizedStringKey? = "CAS Settings"
    var onSuccess: (() -> Void)? = nil

    var body: some View {
        Form {
            Section {
                TextField("Username", text: $ustcCASViewModel.inputUsername)
                    .accessibilityIdentifier("login_username_field")
                    .focused($focusField, equals: .username)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.asciiCapable)
                    .submitLabel(.next)
                    .onSubmit { focusField = .password }

                SecureField("Password", text: $ustcCASViewModel.inputPassword)
                    .accessibilityIdentifier("login_password_field")
                    .focused($focusField, equals: .password)
                    .submitLabel(.done)
                    .onSubmit { focusField = nil }
            } header: {
                if dynamicTypeSize.isAccessibilitySize {
                    Text("University services").textCase(nil)
                } else {
                    Label("University services", systemImage: "graduationcap.fill")
                        .textCase(nil)
                }
            }

            Section {
                Picker("Student Type", selection: $ustcStudentType) {
                    Text("Undergraduate").tag(USTCStudentType.undergraduate)
                    Text("Graduate").tag(USTCStudentType.graduate)
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Student Type").textCase(nil)
            } footer: {
                Text("casHint")
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("login_privacy_notice")
            }
        }
        .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .automatic)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button(action: checkAndLogin) {
                Text("Sign In")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(confirmation.id != nil)
            .accessibilityIdentifier("login_submit_button")
            .frame(maxWidth: 480)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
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
