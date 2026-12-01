import SwiftData
import SwiftUI

struct ConnectionsView: View {
    @EnvironmentObject private var connections: SchoolConnections

    var body: some View {
        List {
            Section {
                ForEach(SchoolProvider.allCases) { provider in
                    NavigationLink {
                        SchoolConnectionView(provider: provider)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(provider.title)
                                .foregroundStyle(PlannerStyle.ink)
                            Text(connections.state(for: provider).statusLabel)
                                .font(.subheadline)
                                .foregroundStyle(PlannerStyle.muted)
                        }
                        .padding(.vertical, 3)
                    }
                    .listRowBackground(PlannerStyle.surface)
                }
            } header: {
                Text("School accounts")
            } footer: {
                Text("Connect a school account and choose which classes to import into your planner.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationTitle("Connections")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            for provider in SchoolProvider.allCases {
                guard !Task.isCancelled else { return }
                await connections.restore(provider)
            }
        }
    }
}

private struct SchoolConnectionView: View {
    let provider: SchoolProvider

    @EnvironmentObject private var connections: SchoolConnections
    @Environment(\.modelContext) private var context
    @State private var selectedCourseIDs: Set<String> = []
    @State private var confirmingDisconnect = false
    @State private var importing = false

    private var state: SchoolConnectionState { connections.state(for: provider) }
    private var availableSelection: Set<String> {
        selectedCourseIDs.intersection(state.courses.map(\.id))
    }
    private var canLoad: Bool {
        state.account != nil && !state.requiresReconnect && state.unavailableReason == nil
    }

    var body: some View {
        List {
            accountSection

            if let reason = state.unavailableReason {
                Section("Availability") {
                    Text(reason)
                        .foregroundStyle(PlannerStyle.ink)
                        .listRowBackground(PlannerStyle.surface)
                }
            } else if canLoad {
                classesSection
                importSection
            }

            if let error = state.error {
                Section("Connection issue") {
                    Label(error, systemImage: "exclamationmark.circle")
                        .foregroundStyle(PlannerStyle.urgency)
                        .listRowBackground(PlannerStyle.surface)
                }
            }

            if state.account != nil || state.requiresReconnect {
                Section {
                    Button("Disconnect", role: .destructive) { confirmingDisconnect = true }
                        .disabled(state.isBusy)
                        .listRowBackground(PlannerStyle.surface)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationTitle(provider.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await restoreAndLoad() }
        .onChange(of: state.isBusy) { _, isBusy in
            // Account restoration can already be running in the Connections list.
            if !isBusy { Task { await loadInitialClasses() } }
        }
        .onChange(of: state.account?.id, initial: true) { _, _ in
            selectedCourseIDs = state.selectedCourseIDs
        }
        .onChange(of: state.courses.map(\.id)) { _, ids in
            if state.hasLoadedCourses { selectedCourseIDs.formIntersection(ids) }
        }
        .confirmationDialog("Disconnect \(provider.title)?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { connections.disconnect(provider) }
        } message: {
            Text("Your imported classes and work stay in the planner.")
        }
    }

    private var accountSection: some View {
        Section("Account") {
            LabeledContent("Status", value: state.statusLabel)
                .listRowBackground(PlannerStyle.surface)
            if let name = nonblank(state.account?.displayName) {
                LabeledContent("Account", value: name)
                    .listRowBackground(PlannerStyle.surface)
            }
            if let lastImport = state.lastImport {
                LabeledContent("Last import") {
                    Text(lastImport, format: .dateTime.month(.abbreviated).day().hour().minute())
                }
                .listRowBackground(PlannerStyle.surface)
            }
            if state.isBusy && !importing {
                ProgressView("Updating connection")
                    .listRowBackground(PlannerStyle.surface)
            }
            if (state.account == nil || state.requiresReconnect), state.unavailableReason == nil {
                Button(state.requiresReconnect ? "Connect again" : "Connect \(provider.title)") {
                    Task { await connectAndLoad() }
                }
                .disabled(state.isBusy)
                .listRowBackground(PlannerStyle.surface)
            }
        }
    }

    private var classesSection: some View {
        Section {
            ForEach(state.courses, id: \.id) { course in
                classRow(course)
            }
            if state.hasLoadedCourses && state.courses.isEmpty {
                Text("No classes were found for this account.")
                    .foregroundStyle(PlannerStyle.muted)
                    .listRowBackground(PlannerStyle.surface)
            }
            Button(state.hasLoadedCourses ? "Refresh classes" : "Load classes", systemImage: "arrow.clockwise") {
                Task { await connections.loadCourses(provider) }
            }
            .disabled(state.isBusy)
            .listRowBackground(PlannerStyle.surface)
        } header: {
            Text("Classes")
        } footer: {
            Text("Choose the classes to import. Connected classes have their own courses in the planner.")
        }
    }

    private var importSection: some View {
        Section {
            Button("Import selected classes", systemImage: "arrow.down.to.line") {
                let selection = availableSelection
                importing = true
                Task {
                    await connections.importCourses(provider, selected: selection, into: context)
                    importing = false
                }
            }
            .disabled(importing || state.isBusy || availableSelection.isEmpty)
            .accessibilityValue(Text("\(availableSelection.count) selected"))
            .listRowBackground(PlannerStyle.surface)
            if importing {
                ProgressView("Importing selected classes")
                    .listRowBackground(PlannerStyle.surface)
            } else if let count = state.importedCount {
                LabeledContent("Records loaded") {
                    Text(count, format: .number)
                }
                .listRowBackground(PlannerStyle.surface)
            }
        } footer: {
            Text("Import again to update work. Previously deleted imports can return.")
        }
    }

    private func classRow(_ course: SchoolCourse) -> some View {
        let isSelected = selectedCourseIDs.contains(course.id)
        return Button {
            if isSelected {
                selectedCourseIDs.remove(course.id)
            } else {
                selectedCourseIDs.insert(course.id)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? PlannerStyle.accent : PlannerStyle.muted)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(course.name)
                        .foregroundStyle(PlannerStyle.ink)
                    if let section = nonblank(course.section) {
                        Text(section)
                            .font(.subheadline)
                            .foregroundStyle(PlannerStyle.muted)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .disabled(state.isBusy)
        .listRowBackground(PlannerStyle.surface)
    }

    private func restoreAndLoad() async {
        if state.account == nil && !state.requiresReconnect {
            await connections.restore(provider)
        }
        await loadInitialClasses()
    }

    private func connectAndLoad() async {
        await connections.connect(provider)
        await loadInitialClasses()
    }

    private func loadInitialClasses() async {
        guard !Task.isCancelled, canLoad, !state.hasLoadedCourses, !state.isBusy, state.error == nil else { return }
        await connections.loadCourses(provider)
    }

    private func nonblank(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}

private extension SchoolConnectionState {
    var statusLabel: String {
        if unavailableReason != nil { return "Setup required" }
        if requiresReconnect { return "Reconnect needed" }
        if account != nil { return "Connected" }
        if isBusy { return "Checking connection" }
        return "Available to connect"
    }
}
