import SwiftData
import SwiftUI

struct FocusHistoryRecap: View {
    let draft: FocusRecapDraft
    let onCommitted: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var focus: FocusController
    @Query private var assignments: [Assignment]
    @Query private var steps: [AssignmentStep]
    @Query private var workSessions: [WorkSession]
    @State private var markStepDone: Bool
    @State private var restartNote = ""
    @State private var savedRecord: FocusSessionRecord?
    @State private var confirmsDiscard = false
    @State private var saveFailed = false

    init(draft: FocusRecapDraft, onCommitted: @escaping () -> Void) {
        self.draft = draft
        self.onCommitted = onCommitted
        let assignmentID = draft.target.assignmentID
        _assignments = Query(filter: #Predicate { $0.id == assignmentID })
        _steps = Query(filter: #Predicate { $0.assignmentID == assignmentID })
        _workSessions = Query(filter: #Predicate { $0.assignmentID == assignmentID })
        _markStepDone = State(initialValue: draft.finishing && draft.target.stepID != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let savedRecord {
                    savedSections(savedRecord)
                } else {
                    reviewSections
                }
            }
            .foregroundStyle(PlannerStyle.ink)
            .scrollContentBackground(.hidden)
            .background(PlannerStyle.background.ignoresSafeArea())
            .navigationTitle(savedRecord == nil ? "End focus" : "Focus recap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if savedRecord == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
            .confirmationDialog("Discard this focus time?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button("Discard time", role: .destructive, action: discard)
            } message: {
                Text("This session’s time won’t appear in Focus History.")
            }
            .alert("Couldn’t save focus progress", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Please try again.")
            }
        }
        .plannerFont()
    }

    @ViewBuilder private var reviewSections: some View {
        Section {
            Text(draft.target.title)
                .plannerHeading(.title2, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
            if draft.target.stepID != nil {
                Text(draft.target.assignmentTitle).foregroundStyle(PlannerStyle.muted)
            }
            LabeledContent("Time worked", value: focusDurationLabel(draft.activeSeconds))
            if draft.activeSeconds == 0 {
                Text("You haven’t worked for a full second yet.")
                    .plannerFont(.footnote)
                    .foregroundStyle(PlannerStyle.muted)
            }
        }
        .listRowBackground(PlannerStyle.surface)

        if openStep != nil {
            Section {
                Toggle("Mark step done", isOn: $markStepDone)
            }
            .listRowBackground(PlannerStyle.surface)
        }

        if draft.activeSeconds > 0 {
            Section {
                TextField("A note for next time", text: $restartNote, axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text("Restart note (optional)")
            } footer: {
                Text("Saved with this session in Focus History.")
            }
            .listRowBackground(PlannerStyle.surface)
        }

        Section {
            if draft.activeSeconds > 0 {
                Button("Log time") { commit(logTime: true) }
                    .plannerFont(.body, weight: .semibold)
            }
            if markStepDone && openStep != nil {
                Button("Mark step done without logging time") { commit(logTime: false) }
            } else if completesStandaloneBlock && plannedBlock != nil {
                Button("Finish planned block without logging time") { commit(logTime: false) }
            }
            Button(draft.activeSeconds > 0 ? "Discard time" : "End session", role: .destructive) {
                if draft.activeSeconds > 0 { confirmsDiscard = true } else { discard() }
            }
        }
        .listRowBackground(PlannerStyle.surface)
    }

    private func savedSections(_ record: FocusSessionRecord) -> some View {
        Group {
            Section {
                LabeledContent("Time logged", value: focusDurationLabel(record.activeSeconds))
                if record.finishedStep {
                    Label("Step completed", systemImage: "checkmark.circle")
                }
            }
            .listRowBackground(PlannerStyle.surface)
            if !record.restartNote.isEmpty {
                Section("Restart note") {
                    Text(record.restartNote)
                }
                .listRowBackground(PlannerStyle.surface)
            }
            Section {
                FocusShareButton(record: record)
            }
            .listRowBackground(PlannerStyle.surface)
        }
    }

    private var openStep: AssignmentStep? {
        guard let assignment = assignments.first, assignment.completedAt == nil else { return nil }
        return steps.first { $0.id == draft.target.stepID && $0.completedAt == nil }
    }

    private var plannedBlock: WorkSession? {
        workSessions.first { $0.id == draft.target.workSessionID && $0.completedAt == nil }
    }

    private var completesStandaloneBlock: Bool {
        draft.finishing && draft.target.stepID == nil
    }

    private func commit(logTime: Bool) {
        guard focus.run?.history?.id == draft.id else { dismiss(); return }
        let step = markStepDone ? openStep : nil

        do {
            let record = logTime ? try focus.stageHistory(
                in: context, finishedStep: step != nil, restartNote: restartNote, at: draft.stoppedAt
            ) : nil
            guard !logTime || record != nil else {
                saveFailed = true
                return
            }
            if let step {
                step.completedAt = draft.stoppedAt
                if let assignment = assignments.first, assignment.pinnedStepID == step.id {
                    assignment.pinnedStepID = nil
                }
            }
            if step != nil || completesStandaloneBlock {
                plannedBlock?.completedAt = draft.stoppedAt
            }
            try context.save()
            savedRecord = record
            onCommitted()
            if record == nil { dismiss() }
        } catch {
            context.rollback()
            saveFailed = true
        }
    }

    private func discard() {
        guard focus.run?.history?.id == draft.id else { dismiss(); return }
        onCommitted()
        dismiss()
    }
}
