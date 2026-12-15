//
//  ServerAccountView.swift
//  Life@USTC
//
//  Created on 2026/4/17.
//

import SwiftUI

struct ServerAccountView: View {
    @Bindable private var store = ServerAccountStore.shared

    var body: some View {
        List {
            if let user = store.user {
                Section {
                    HStack(spacing: 12) {
                        if let imageURL = user.image,
                            let url = URL(string: imageURL)
                        {
                            AsyncImage(url: url) { image in
                                image.resizable()
                            } placeholder: {
                                Circle().fill(.quaternary)
                            }
                            .frame(width: 48, height: 48)
                            .clipShape(Circle())
                        } else {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.system(size: 48))
                                .foregroundStyle(.secondary)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(user.name ?? user.username ?? "User".localized)
                                .font(.headline)
                            if let email = user.email {
                                Text(email)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    NavigationLink {
                        ServerAccountManagementView()
                    } label: {
                        Label("Account Management", systemImage: "person.crop.circle.badge.gearshape")
                    }
                    .accessibilityIdentifier("server_account_management")
                    NavigationLink {
                        ServerAccountActivityView()
                    } label: {
                        Label("This App's Activity", systemImage: "list.bullet.rectangle")
                    }
                    .accessibilityIdentifier("server_account_activity")
                }

                Section {
                    Button(role: .destructive) {
                        store.logout()
                    } label: {
                        Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                }
            } else if store.isAuthenticated {
                Section {
                    HStack {
                        Text("Loading account…")
                        Spacer()
                        ProgressView()
                    }
                }
            } else {
                Section {
                    VStack(spacing: 16) {
                        Image(systemName: "server.rack")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)

                        Text("Sign in to Life@USTC to manage tasks, post comments and sync your data.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        Button {
                            Task { await store.login() }
                        } label: {
                            if store.isLoading {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Text("Sign In")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isLoading)
                    }
                    .padding(.vertical, 8)
                }
            }

            Section {
                LabeledContent("Server", value: ServerClient.shared.baseURL.host() ?? "")
                LabeledContent("Sign-in status", value: store.isAuthenticated ? "Signed in".localized : "Not signed in".localized)
            } header: {
                Text("Server Info")
            }

            if let error = store.error {
                Section {
                    Text(error)
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }
        }
        .navigationTitle("Server Account")
        .accountToolbar()
        .task { await store.loadUser() }
    }
}

#Preview {
    NavigationStack {
        ServerAccountView()
    }
}
