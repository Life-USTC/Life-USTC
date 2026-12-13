import SwiftUI

struct CalendarExportButton: View {
    let export: CalendarExport
    @State private var saving = false
    @State private var showResult = false
    @State private var result: LocalizedStringKey = ""

    var body: some View {
        Button {
            saving = true
            Task {
                result = await save()
                saving = false
                showResult = true
            }
        } label: {
            if saving {
                ProgressView().accessibilityLabel("Saving to Calendar")
            } else {
                Label("Save to Calendar", systemImage: "calendar.badge.plus")
            }
        }
        .disabled(saving)
        .alert("Save to Calendar", isPresented: $showResult) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(result)
        }
    }

    @MainActor
    private func save() async -> LocalizedStringKey {
        do {
            try await CalendarSaveHelper.save(export) { ServerAccountStore.shared.calendarExportSession }
            return "Calendar updated."
        } catch CalendarExportError.empty {
            return "There are no events to save."
        } catch CalendarExportError.accessDenied {
            return "Allow full calendar access for Life@USTC in Settings, then try again."
        } catch CalendarExportError.notWritable {
            return "Choose a writable calendar account in Settings, then try again."
        } catch CalendarExportError.inProgress {
            return "A calendar export is already in progress."
        } catch CalendarExportError.accountUnavailable {
            return "Check your account and reload the schedule before saving again."
        } catch {
            return "Could not update the calendar. Please try again."
        }
    }
}
