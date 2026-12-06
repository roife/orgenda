import SwiftUI
import UIKit

struct OrgItemEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let store: WorkspaceStore
    private let isNew: Bool
    @State private var originalDraft: OrgItem
    private let captureDate: Date
    @State private var draft: OrgItem
    @State private var tagsText: String
    @State private var showsSource = false
    @State private var showsDiscardConfirmation = false
    @State private var showsSaveFailure = false
    @State private var hasConfiguredTime: Bool
    @State private var stateNote = ""
    @State private var showsArchiveConfirmation = false
    @State private var showsMoveFailure = false
    @State private var isMoving = false
    @State private var isArchiving = false
    @State private var latestItem: OrgItem?
    @State private var showsDraftCopied = false
    @FocusState private var focusedField: OrgItemEditorField?
    @ScaledMetric(relativeTo: .body) private var notesMinimumHeight = 120.0

    init(store: WorkspaceStore, draft: OrgItem, proposedState: OrgWorkflowState? = nil) {
        self.store = store
        let newItem = store.item(withID: draft.id) == nil
        isNew = newItem
        captureDate = draft.agendaDate ?? .now
        var initial = draft
        if newItem {
            initial.state = store.workflow(for: initial.source.file).initial
        }
        _originalDraft = State(initialValue: initial)
        var editing = initial
        if let proposedState { editing.state = proposedState }
        _draft = State(initialValue: editing)
        _tagsText = State(initialValue: initial.tags.joined(separator: ", "))
        _hasConfiguredTime = State(initialValue: initial.hasTime)
    }

    var body: some View {
        let fileWorkflow = store.workflow(for: draft.source.file)
        NavigationStack {
            presentedEditor(workflow: fileWorkflow)
        }
        .environment(\.workspaceConfiguration, store.configuration)
        .environment(\.orgWorkflow, fileWorkflow)
        .disabled(isMoving)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isMoving {
                ProgressView(isArchiving ? "Archiving item…" : "Moving item…")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, OrgendaSpacing.pageMargin)
                    .padding(.vertical, OrgendaSpacing.contentInset)
                    .background(.regularMaterial)
                    .accessibilityIdentifier("item.editor.moveProgress")
            }
        }
        .tint(OrgendaTheme.accent)
        .interactiveDismissDisabled(hasChanges || isMoving)
    }

    private func styledEditor(workflow: WorkspaceConfiguration.Workflow) -> some View {
        editorForm(workflow: workflow)
        .accessibilityIdentifier("item.editor.form")
        .scrollDismissesKeyboard(.interactively)
        .animation(OrgendaMotion.geometryAnimation(.selection, reduceMotion: reduceMotion), value: draft.scheduled != nil)
        .animation(OrgendaMotion.geometryAnimation(.selection, reduceMotion: reduceMotion), value: draft.deadline != nil)
        .animation(OrgendaMotion.geometryAnimation(.selection, reduceMotion: reduceMotion), value: draft.hasTime)
        .navigationTitle(isNew ? "New Item" : "Edit Item")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", systemImage: "xmark", role: .cancel) {
                    if hasChanges {
                        showsDiscardConfirmation = true
                    } else {
                        dismiss()
                    }
                }
                .labelStyle(.iconOnly)
                .disabled(isMoving)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isNew ? "Add" : "Save", systemImage: "checkmark", role: .confirm) {
                    commit()
                }
                .labelStyle(.iconOnly)
                .disabled(!canSave || isMoving)
                .accessibilityIdentifier("item.editor.save")
            }
        }
    }

    private func observedEditor(workflow: WorkspaceConfiguration.Workflow) -> some View {
        styledEditor(workflow: workflow)
        .task { if isNew { focusedField = .title } }
        .onChange(of: draft.kind) { _, kind in
            if kind == .event && draft.eventDate == nil {
                draft.eventDate = draft.scheduled ?? draft.deadline ?? captureDate
                draft.scheduled = nil
            }
        }
    }

    private func presentedEditor(workflow: WorkspaceConfiguration.Workflow) -> some View {
        observedEditor(workflow: workflow)
        .alert("Discard changes?", isPresented: $showsDiscardConfirmation) {
            Button("Keep Editing", role: .cancel) {}
            Button("Discard Changes", role: .destructive) { dismiss() }
        } message: {
            Text("Your changes haven't been saved.")
        }
        .alert("Couldn't Save Changes", isPresented: $showsSaveFailure) {
            Button("Copy draft") { copyDraft() }
            if !isNew, let current = store.item(withID: originalDraft.id) {
                Button("View latest version") { latestItem = current }
            }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("The source file may have changed or be unavailable. Your draft is still here.")
        }
        .alert("Draft copied", isPresented: $showsDraftCopied) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your draft was copied as Org text. You can paste it into another document.")
        }
        .sheet(item: $latestItem) { item in
            NavigationStack {
                OrgSourceView(item: item, originalSource: store.exactSource(for: item))
                    .navigationTitle("Latest version")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Keep Editing") { latestItem = nil }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Copy draft and reload") { reloadLatestKeepingCopy() }
                        }
                    }
            }
        }
        .confirmationDialog("Archive this item?", isPresented: $showsArchiveConfirmation, titleVisibility: .visible) {
            Button("Archive item", role: .destructive) {
                Task { await moveItem(to: nil) }
            }
        } message: {
            Text("The complete subtree moves to the archive configured for this file.")
        }
        .alert("Couldn't Move Item", isPresented: $showsMoveFailure) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.operationError ?? String(localized: "The source file may have changed. Your item is still available."))
        }
        .navigationDestination(isPresented: $showsSource) {
            OrgSourceView(
                item: preparedDraft,
                originalSource: hasChanges ? nil : store.exactSource(for: originalDraft)
            )
        }
    }

    private func editorForm(workflow: WorkspaceConfiguration.Workflow) -> some View {
        Form {
            titleSection
            OrgItemScheduleSection(
                draft: $draft, hasConfiguredTime: $hasConfiguredTime, captureDate: captureDate,
                usesEventTimestamp: draft.eventDate != nil,
                onDismissKeyboard: { focusedField = nil }
            )
            OrgItemDetailsSection(
                draft: $draft, tagsText: $tagsText, focusedField: $focusedField,
                workflow: workflow
            )
            stateNoteSection
            repeatSection
            appointmentSection
            notesSection
            habitHistorySection
            sourceSection
            moveSection
        }
    }

    private var titleSection: some View {
        Section {
            TextField("Add a title", text: $draft.title, axis: .vertical)
                .font(.title3.weight(.semibold))
                .foregroundStyle(isNew && (draft.kind == .note || draft.kind == .event) ? OrgendaTheme.ink : draft.workflowTitleColor)
                .lineLimit(1...4)
                .focused($focusedField, equals: .title)
                .accessibilityLabel("Title")
                .accessibilityIdentifier("item.editor.title")
        } header: {
            Text("Title")
        }
    }

    @ViewBuilder
    private var stateNoteSection: some View {
        if requiresStateNote {
            Section {
                TextField("Reason for this status change", text: $stateNote, axis: .vertical)
                    .lineLimit(2...6)
                    .focused($focusedField, equals: .stateNote)
                    .accessibilityIdentifier("item.editor.stateNote")
            } header: {
                Text("Status note")
            } footer: {
                Text("Your Org workflow requires a note for this status change.")
                    .font(.subheadline)
            }
        }
    }

    private var repeatSection: some View {
        Section {
            OrgRecurrenceEditor(
                recurrence: $draft.recurrence,
                identifier: "item.editor.recurrence"
            )
            .disabled(draft.agendaDate == nil)
        } footer: {
            if draft.agendaDate == nil {
                Text("Add a date to set a repeat schedule.")
                    .font(.subheadline)
            }
        }
    }

    @ViewBuilder
    private var appointmentSection: some View {
        if draft.properties["APPT_WARNTIME"] != nil {
            Section {
                Stepper("Warn before · \(appointmentWarningMinutes.wrappedValue) min", value: appointmentWarningMinutes, in: 0...1440, step: 5)
            } footer: {
                Text("Saved as APPT_WARNTIME for your Org appointment reminders.")
                    .font(.subheadline)
            }
        }
    }

    private var notesSection: some View {
        Section("Notes") {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.body)
                    .frame(minHeight: notesMinimumHeight)
                    .focused($focusedField, equals: .notes)
                    .accessibilityLabel("Notes")
                if draft.body.isEmpty {
                    Text("Add context, a checklist, or a link…")
                        .foregroundStyle(.secondary)
                        .padding(OrgendaSpacing.textEditorPlaceholderInsets)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    @ViewBuilder
    private var habitHistorySection: some View {
        if draft.kind == .habit {
            let calendar = Calendar.autoupdatingCurrent
            let cutoff = calendar.date(byAdding: .day, value: -27, to: calendar.startOfDay(for: .now)) ?? .distantPast
            let recentDays = Set(draft.habitHistory.lazy.filter { $0 >= cutoff }.map { $0.orgendaDayKey(in: calendar) })
            Section("28-day history") {
                HabitHistoryView(completedDates: recentDays)
            }
        }
    }

    private var sourceSection: some View {
        Section("Source") {
            Button("Preview Org", systemImage: "chevron.left.forwardslash.chevron.right") {
                focusedField = nil
                showsSource = true
            }
            LabeledContent("File") {
                Text(draft.source.file)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("item.editor.sourceFile")
            if !isNew {
                LabeledContent("Line", value: "\(draft.source.startLine)")
            }
        }
    }

    @ViewBuilder
    private var moveSection: some View {
        if !isNew {
            Section {
                NavigationLink {
                    OrgItemRefileDestinations(
                        store: store,
                        item: originalDraft,
                        isMoving: isMoving,
                        onMove: { target in Task { await moveItem(to: target) } }
                    )
                } label: {
                    Label("Move to…", systemImage: "folder")
                }
                Button("Archive item", systemImage: "archivebox", role: .destructive) {
                    showsArchiveConfirmation = true
                }
            } footer: {
                if hasChanges { Text("Save your changes before moving or archiving this item.") }
            }
            .disabled(hasChanges || isMoving)
        }
    }

    private var requiresStateNote: Bool {
        guard !isNew else { return false }
        return OrgWorkflowOperations.requiresNote(
            replacing: originalDraft,
            with: draft,
            logging: store.configuration.logging
        )
    }

    private var canSave: Bool {
        !trimmedTitle.isEmpty
            && OrgRepeater.isValid(draft.recurrence)
            && (!requiresStateNote || !stateNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private var appointmentWarningMinutes: Binding<Int> {
        Binding(
            get: { Int(draft.properties["APPT_WARNTIME"] ?? "15") ?? 15 },
            set: { draft.properties["APPT_WARNTIME"] = String($0) }
        )
    }

    private func moveItem(to target: OrgRefileTarget?) async {
        guard !hasChanges && !isMoving else { return }
        isArchiving = target == nil
        isMoving = true
        let success: Bool
        if let target { success = await store.moveItem(originalDraft, to: target) }
        else { success = await store.archiveItem(originalDraft) }
        isMoving = false
        OrgendaHaptics.result(success)
        if success { dismiss() } else { showsMoveFailure = true }
    }

    private var trimmedTitle: String {
        draft.title.split(whereSeparator: { $0.isNewline })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var preparedDraft: OrgItem {
        var item = draft
        item.title = trimmedTitle
        item.tags = parsedTags
        return item
    }

    private var draftSource: String {
        OrgSourceView.source(for: preparedDraft, stateNote: stateNote)
    }

    private func copyDraft() {
        UIPasteboard.general.string = draftSource
        showsDraftCopied = true
    }

    private func reloadLatestKeepingCopy() {
        guard let current = store.item(withID: originalDraft.id) else {
            latestItem = nil
            showsSaveFailure = true
            return
        }
        UIPasteboard.general.string = draftSource
        originalDraft = current
        draft = current
        tagsText = current.tags.joined(separator: ", ")
        hasConfiguredTime = current.hasTime
        stateNote = ""
        latestItem = nil
        showsDraftCopied = true
    }

    private var parsedTags: [String] {
        tagsText.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var hasChanges: Bool {
        draft != originalDraft || tagsText != originalDraft.tags.joined(separator: ", ")
            || !stateNote.isEmpty
    }

    private func commit() {
        focusedField = nil
        if store.save(preparedDraft, original: isNew ? nil : originalDraft,
                      stateNote: requiresStateNote ? stateNote : nil) {
            OrgendaHaptics.result(true)
            dismiss()
        } else {
            OrgendaHaptics.result(false)
            showsSaveFailure = true
        }
    }
}
