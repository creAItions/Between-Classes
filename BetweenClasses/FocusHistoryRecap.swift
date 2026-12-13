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
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let savedRecord {
                        FocusRecordSummary(record: savedRecord)
                        FocusShareButton(record: savedRecord)
                    } else {
                        reviewSections
                    }
                }
                .padding(20)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .foregroundStyle(PlannerStyle.ink)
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
        VStack(alignment: .leading, spacing: 5) {
            Text(draft.target.title)
                .plannerHeading(.largeTitle, weight: .semibold)
                .accessibilityAddTraits(.isHeader)
            if draft.target.stepID != nil {
                Text(draft.target.assignmentTitle).foregroundStyle(PlannerStyle.muted)
            }
        }
        LabeledContent("Time worked", value: focusDurationLabel(draft.activeSeconds))
            .plannerFont(.headline)
        if draft.activeSeconds == 0 {
            Text("You haven’t worked for a full second yet.")
                .plannerFont(.footnote)
                .foregroundStyle(PlannerStyle.muted)
        }
        Divider().overlay(PlannerStyle.rule)
        if openStep != nil {
            Toggle("Mark step done", isOn: $markStepDone)
                .frame(minHeight: 44)
        }

        if draft.activeSeconds > 0 {
            VStack(alignment: .leading, spacing: 7) {
                Text("Restart note (optional)")
                    .plannerFont(.subheadline, weight: .semibold)
                TextField("A note for next time", text: $restartNote, axis: .vertical)
                    .lineLimit(2...5)
                    .padding(12)
                    .background(PlannerStyle.surface, in: RoundedRectangle(cornerRadius: 12))
                Text("Saved with this session in Focus history.")
                    .plannerFont(.footnote)
                    .foregroundStyle(PlannerStyle.muted)
            }
            Button {
                commit(logTime: true)
            } label: {
                Text("Log time")
                    .plannerFont(.body, weight: .semibold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .foregroundStyle(PlannerStyle.accentText)
        }

        VStack(spacing: 4) {
            if markStepDone && openStep != nil {
                Button("Mark step done without logging time") { commit(logTime: false) }
                    .frame(minHeight: 44)
            } else if completesStandaloneBlock && plannedBlock != nil {
                Button("Finish planned block without logging time") { commit(logTime: false) }
                    .frame(minHeight: 44)
            }
            Button(draft.activeSeconds > 0 ? "Discard time" : "End session", role: .destructive) {
                if draft.activeSeconds > 0 { confirmsDiscard = true } else { discard() }
            }
            .foregroundStyle(PlannerStyle.urgency)
            .frame(minHeight: 44)
        }
        .foregroundStyle(PlannerStyle.accent)
        .frame(maxWidth: .infinity)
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
