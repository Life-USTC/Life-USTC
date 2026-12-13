//
//  FeedSettingsPage.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/2/1.
//

import SwiftData
import SwiftUI

struct FeedSettingsPage: View {
    @Query private var sources: [FeedSource]
    @AppStorage(FeedSelection.key, store: .standard) private var selection = FeedSelection()
    @State private var refreshID = 0
    @State private var refreshError: String?
    var dismissAction: (() -> Void)? = nil

    var body: some View {
        List {
            if let refreshError {
                ListLoadErrorRow(message: refreshError) { refreshID += 1 }
            }
            Section {
                // The stored choice applies to every source with the same name.
                ForEach(Set(sources.map(\.name)).sorted(), id: \.self) { name in
                    Toggle(name, isOn: Binding(
                        get: { selection.shows(name) },
                        set: { selection.setVisible($0, name: name) }
                    ))
                }
            } footer: {
                Text("Hidden sources stop refreshing. Turn a source back on to see its saved articles.")
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    refreshID += 1
                } label: {
                    Label("Refresh List", systemImage: "arrow.clockwise")
                }
            }

            if let dismissAction {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismissAction()
                    } label: {
                        Label("Done", systemImage: "xmark")
                    }
                }
            }
        }
        .navigationTitle("Feed Source Settings")
        .task(id: refreshID) {
            refreshError = nil
            do {
                try await FeedSource.update()
            } catch {
                guard !Task.isCancelled else { return }
                refreshError = error.localizedDescription
            }
        }
    }
}
