import EventKit
import EventKitUI
import SwiftUI

struct CalendarExportSheet: UIViewControllerRepresentable {
    let title: String
    let startsAt: Date
    let endsAt: Date
    var location = ""
    var notes = ""

    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let editor = EKEventEditViewController()
        let event = EKEvent(eventStore: context.coordinator.store)
        event.title = title
        event.startDate = startsAt
        event.endDate = endsAt
        event.location = location.isEmpty ? nil : location
        event.notes = notes.isEmpty ? nil : notes
        editor.eventStore = context.coordinator.store
        editor.event = event
        editor.editViewDelegate = context.coordinator
        return editor
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let store = EKEventStore()
        let dismiss: DismissAction

        init(dismiss: DismissAction) {
            self.dismiss = dismiss
        }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            dismiss()
        }
    }
}
