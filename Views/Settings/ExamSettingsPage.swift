//
//  ExamSettingsPage.swift
//  Life@USTC
//
//  Created by Tiankai Ma on 2023/2/1.
//

import SwiftUI

struct ExamSettingsPage: View {
    @AppStorage(ExamOrder.preferenceKey, store: UserDefaults.appGroup)
    private var hiddenExamName: [String] = []
    @State private var originalNames: [String] = []

    private func delete(at offsets: IndexSet) {
        hiddenExamName.remove(atOffsets: offsets)
    }

    var body: some View {
        List {
            Section {
                ForEach(hiddenExamName.indices, id: \.self) { index in
                    TextField("Name", text: $hiddenExamName[index])
                }
                .onDelete(perform: delete)

                Button {
                    hiddenExamName.append("")
                } label: {
                    Label("Add new", systemImage: "plus")
                }
                .disabled(hiddenExamName.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            } header: {
                Text("Show these exams last").textCase(.none)
            } footer: {
                Text("Matching courses appear last within each exam group. Widgets use the same order.")
            }
        }
        .navigationTitle("Exam Settings")
        .onAppear { originalNames = hiddenExamName }
        .onDisappear {
            if originalNames != hiddenExamName { Exam.reloadWidgets() }
        }
    }
}
