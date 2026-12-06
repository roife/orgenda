import SwiftUI

struct AgendaView: View {
    typealias Perspective = OrgAgendaPerspective

    enum Mode {
        case agenda
        case calendar
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.orgendaCalendarMinimumDensity) private var calendarMinimumDensity
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    @Bindable var store: WorkspaceStore
    let mode: Mode
    let onCapture: (Date?) -> Void
    let onShowInFile: (OrgItem) -> Void
    let onShowOverdue: () -> Void
    @Binding var perspective: Perspective
    @State private var visitedPerspectives: Set<Perspective>
    @State private var editorItem: OrgItem?
    @State private var proposedState: OrgWorkflowState?
    @State private var showsCompletionError = false
    @State private var reschedulingItem: OrgItem?
    @State private var gestureUndo: WorkspaceGestureUndo?

    init(
        store: WorkspaceStore,
        mode: Mode = .agenda,
        perspective: Binding<Perspective>,
        onCapture: @escaping (Date?) -> Void,
        onShowInFile: @escaping (OrgItem) -> Void,
        onShowOverdue: @escaping () -> Void
    ) {
        self.store = store
        self.mode = mode
        self.onCapture = onCapture
        self.onShowInFile = onShowInFile
        self.onShowOverdue = onShowOverdue
        _perspective = perspective
        _visitedPerspectives = State(initialValue: [perspective.wrappedValue])
    }

    private var showsPerspectiveMenu: Bool { tabBarPlacement != .sidebar }
    private var canChoosePerspective: Bool {
        showsPerspectiveMenu && !store.isStartingWorkspace && !store.isPerformingFileAction
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                if store.isStartingWorkspace {
                    AgendaStartupSkeleton(
                        date: store.selectedDate,
                        showsCalendar: displayedPerspective == .agenda,
                        compactRows: mode == .agenda
                    )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    ForEach(availablePerspectives.filter { visitedPerspectives.contains($0) }) { option in
                        perspectiveContent(option)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .opacity(perspective == option ? 1 : 0)
                            .zIndex(perspective == option ? 1 : 0)
                            .allowsHitTesting(perspective == option)
                            .accessibilityHidden(perspective != option)
                            .animation(OrgendaMotion.animation(.content, reduceMotion: reduceMotion), value: perspective)
                    }
                }
            }
            .background(OrgendaTheme.background)
            .navigationTitle(mode == .agenda ? displayedPerspective.title
                             : !showsPerspectiveMenu ? String(localized: "Calendar") : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarTitleMenu {
                if mode == .agenda && canChoosePerspective { perspectivePicker }
            }
            // Regular iPad tabs share the top navigation area. Keep its inset
            // even when Calendar supplies its own date heading below the tabs.
            .toolbar(mode == .calendar && showsPerspectiveMenu && calendarMinimumDensity == .week
                     ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                if mode == .agenda {
                    if !canChoosePerspective {
                        ToolbarItem(placement: .principal) {
                            Text(displayedPerspective.title)
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("agenda.currentPerspective")
                        }
                    }
                    OrgendaCaptureToolbar {
                        onCapture(nil)
                    }
                }
            }
            .sheet(item: $editorItem) { item in
                OrgItemEditor(store: store, draft: item, proposedState: proposedState)
                    .onDisappear { proposedState = nil }
            }
            .sheet(item: $reschedulingItem) { item in
                AgendaRescheduleSheet(item: item) { date in reschedule(item, to: date) }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let change = gestureUndo {
                    AgendaGestureUndoBanner(
                        label: change.label,
                        onUndo: {
                            if !store.undoGesture(change) { showsCompletionError = true }
                            gestureUndo = nil
                        },
                        onDismiss: { gestureUndo = nil }
                    )
                }
            }
            .sensoryFeedback(.selection, trigger: perspective)
            .alert("Couldn't Update Item", isPresented: $showsCompletionError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.operationError ?? String(localized: "The source changed. Please reopen this item."))
            }
        }
        .onChange(of: perspective, initial: true) { _, option in
            visitedPerspectives.insert(option)
        }
    }

    private var availablePerspectives: [Perspective] {
        if mode == .calendar { return [.agenda] }
        return store.dashboardPerspectives
    }

    private var displayedPerspective: Perspective {
        if mode == .calendar { return .agenda }
        if store.isStartingWorkspace {
            return .dashboard
        }
        return availablePerspectives.first(where: { $0 == perspective }) ?? .dashboard
    }

    private func selectPerspective(_ option: Perspective) {
        visitedPerspectives.insert(option)
        perspective = option
    }

    private var perspectivePicker: some View {
        Picker("Dashboard view", selection: Binding(
            get: { perspective },
            set: selectPerspective
        )) {
            ForEach(availablePerspectives) { option in
                Label(option.menuTitle, systemImage: option.symbol)
                    .tag(option)
                    .accessibilityIdentifier("agenda.mode.\(option.controlID)")
            }
        }
    }

    @ViewBuilder
    private func perspectiveContent(_ option: Perspective) -> some View {
        switch option {
        // Keep Calendar's fixed date header separate from its timeline, while
        // allowing its scroll views to extend beneath the system tab bar.
        case .agenda:
            AgendaCalendarView(
                store: store, isActive: perspective == .agenda,
                onCapture: onCapture, onReschedule: reschedule,
                onToggle: toggle, onOpen: { editorItem = store.item(withID: $0.id) ?? $0 },
                onShowInFile: onShowInFile,
                onShowOverdue: onShowOverdue,
                row: { configuredItem($0, in: option) }
            )
        case .overdue:
            AgendaOverdueList(groupedItems: store.groupedOverdueItems()) { configuredItem($0, in: option) }
        case .todos:
            AgendaTodoList(groupedItems: store.groupedOpenTodos()) { configuredItem($0, in: option) }
        default:
            AgendaPerspectiveContent(
                option: option, groups: store.agendaGroups(for: option),
                deadlines: option == .dashboard ? store.upcomingDeadlines() : [],
                overdue: option == .dashboard ? store.overdueItems : [],
                row: { configuredItem($0, in: option) }
            )
        }
    }

    private func configuredItem(_ item: OrgItem, in option: Perspective) -> some View {
        OrgItemRow(
            item: item,
            onToggle: { toggle(item) },
            onOpen: { editorItem = store.item(withID: item.id) ?? item },
            onReschedule: { reschedulingItem = store.item(withID: item.id) ?? item },
            onShowInFile: { onShowInFile(item) },
            dragItem: item.hasWorkflowState && item.kind != .event ? (store.item(withID: item.id) ?? item) : nil,
            topPadding: mode == .agenda ? OrgendaSpacing.inlineGap : OrgendaSpacing.contentInset,
            bottomPadding: mode == .agenda ? OrgendaSpacing.rowInset : OrgendaSpacing.contentInset,
            tagSpacing: mode == .agenda ? OrgendaSpacing.textGap : OrgendaSpacing.inlineGap,
            // Perspectives keep their scroll views alive. Remove just the
            // inactive rows' swipe hosts so returning starts with actions closed.
            allowsSwipeActions: mode != .calendar && perspective == option
        )
        .listRowInsets(EdgeInsets(top: 0, leading: OrgendaSpacing.pageMargin, bottom: 0, trailing: OrgendaSpacing.pageMargin))
        .listRowSeparator(.hidden)
    }

    private func toggle(_ item: OrgItem) {
        if item.hasWorkflowState {
            let target = store.workflow(for: item.source.file).toggled(item.state)
            if OrgWorkflowOperations.requiresNote(from: item.state, to: target)
                || (target.isTerminal && store.configuration.logging.done == .note) {
                proposedState = target
                editorItem = item
                return
            }
        }
        withAnimation(OrgendaMotion.geometryAnimation(.selection, reduceMotion: reduceMotion)) {
            let label = item.state.isTerminal ? String(localized: "Task reopened")
                : (item.isRepeatingEvent ? String(localized: "Occurrence completed")
                   : (item.kind == .habit && item.recurrence != nil ? String(localized: "Habit completed") : String(localized: "Task completed")))
            let change = store.gestureChange(for: item, label: label) {
                store.toggleDone(item)
            }
            if let change {
                gestureUndo = change
                if item.state.isTerminal { OrgendaHaptics.selectionChanged() }
                else { OrgendaHaptics.result(true) }
            }
        }
        if store.operationError != nil {
            OrgendaHaptics.result(false)
            showsCompletionError = true
        }
    }

    private func reschedule(_ item: OrgItem, to date: Date) {
        if let change = store.reschedule(item, to: date) {
            gestureUndo = change
            OrgendaHaptics.result(true)
        }
        if store.operationError != nil {
            OrgendaHaptics.result(false)
            showsCompletionError = true
        }
    }
}

private struct AgendaGestureUndoBanner: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let label: String
    let onUndo: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: OrgendaSpacing.compactInset))
            : AnyLayout(HStackLayout(spacing: OrgendaSpacing.contentInset))
        layout {
            Text(label)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: OrgendaSpacing.rowInset) {
                Button("Undo", systemImage: "arrow.uturn.backward", action: onUndo)
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline.bold())
                    .foregroundStyle(OrgendaTheme.accentText)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("agenda.gesture.undo")
                Button("Dismiss", systemImage: "xmark", action: onDismiss)
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
            }
            .fixedSize()
            .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, alignment: .trailing)
        }
        .buttonStyle(.plain)
        .padding(.leading, OrgendaSpacing.pageMargin)
        .padding(.trailing, OrgendaSpacing.compactInset)
        .padding(.vertical, OrgendaSpacing.compactInset)
        .glassEffect(.regular, in: OrgendaCorners.glass)
        .padding(.horizontal, OrgendaSpacing.pageMargin)
        .padding(.bottom, OrgendaSpacing.rowInset)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity, alignment: .center)
    }
}
