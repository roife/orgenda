import SwiftUI

struct AgendaCalendarView<Row: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.orgendaCalendarMinimumDensity) private var minimumDensity
    @Bindable var store: WorkspaceStore
    let isActive: Bool
    let onCapture: (Date?) -> Void
    let onReschedule: (OrgItem, Date) -> Void
    let onToggle: (OrgItem) -> Void
    let onOpen: (OrgItem) -> Void
    let onShowInFile: (OrgItem) -> Void
    let onShowOverdue: () -> Void
    @ViewBuilder let row: (OrgItem) -> Row
    @State private var density: OrgendaCalendar.Density = .week
    @State private var timelineScrollRequest = 0
    @State private var scrollTracker = TimelineScrollTracker()
    @State private var journalCapture: JournalCapture?

    private struct JournalCapture: Identifiable {
        let date: Date
        var id: Date { date }
    }

    var body: some View {
        GeometryReader { geometry in
            let usesColumns = UIDevice.current.userInterfaceIdiom == .pad
                && minimumDensity == .month
                && geometry.size.width >= 700 && !dynamicTypeSize.isAccessibilitySize
            calendarLayout(usesColumns: usesColumns, availableSize: geometry.size)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("calendar.layout")
                .accessibilityValue(usesColumns ? "Columns" : "Stacked")
                .onChange(of: usesColumns) { _, _ in
                    // AnyLayout keeps the panels alive while resizing. Re-anchor
                    // the timeline to the selected day after its width changes.
                    scrollTracker.scrollSelection = nil
                    timelineScrollRequest &+= 1
                }
        }
        .sheet(item: $journalCapture) { capture in
            JournalComposer(store: store, date: capture.date)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: dynamicTypeSize.isAccessibilitySize) { _, usesAccessibilityText in
            // Reserve room for the agenda on entry to larger text sizes.
            // Subsequent manual Month/Year choices remain under user control.
            if usesAccessibilityText {
                density = minimumDensity
            }
        }
        .onChange(of: dynamicTypeSize) { _, _ in
            // Larger section headers change timeline geometry; keep the selected
            // day in view instead of leaving the same obsolete pixel offset.
            scrollTracker.scrollSelection = nil
            timelineScrollRequest &+= 1
        }
    }

    @ViewBuilder
    private func calendarLayout(usesColumns: Bool, availableSize: CGSize) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            AgendaCalendarTabletLayout(usesColumns: usesColumns, availableSize: availableSize) {
                calendarPanel
            } detail: {
                contentPanel
            }
        } else {
            VStack(spacing: 0) {
                calendarPanel
                contentPanel
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var calendarPanel: some View {
        AgendaCalendarHeaderPanel(
            store: store,
            density: $density,
            isActive: isActive,
            onCapture: { onCapture(store.selectedDate) },
            onCaptureJournal: { journalCapture = JournalCapture(date: store.selectedDate) },
            onReschedule: onReschedule,
            onReturnToday: {
                scrollTracker.scrollSelection = nil
                timelineScrollRequest &+= 1
            }
        )
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("calendar.datePanel")
    }

    private var contentPanel: some View {
        AgendaTimelineView(
            store: store,
            isActive: isActive,
            scrollRequest: timelineScrollRequest,
            scrollTracker: scrollTracker,
            onToggle: onToggle,
            onOpen: onOpen,
            onShowInFile: onShowInFile,
            onShowOverdue: onShowOverdue,
            row: row
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("calendar.contentPanel")
    }
}

/// Decouples calendar density / date-header updates from the 396-day timeline.
private struct AgendaCalendarHeaderPanel: View {
    @Bindable var store: WorkspaceStore
    @Binding var density: OrgendaCalendar.Density
    let isActive: Bool
    let onCapture: () -> Void
    let onCaptureJournal: () -> Void
    let onReschedule: (OrgItem, Date) -> Void
    let onReturnToday: () -> Void

    var body: some View {
        OrgendaCalendar(
            selectedDate: $store.selectedDate,
            density: $density,
            markedDates: store.markedCalendarDays,
            showsNavigationControls: isActive,
            controlsInHeader: true,
            onCapture: onCapture,
            onCaptureJournal: onCaptureJournal,
            onScheduleTask: { transfer, date in onReschedule(transfer.item, date) },
            onReturnToday: onReturnToday
        )
    }
}

/// Non-observable scroll bookkeeping so 120Hz scroll visibility & phase updates
/// never trigger SwiftUI body re-evaluations.
private final class TimelineScrollTracker {
    var topVisibleDayKey: String?
    var scrollSelection: Date?
    var isScrolling = false
}

/// Decouples timeline scrolling and per-day item/journal rendering from calendar density.
private struct AgendaTimelineView<Row: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let store: WorkspaceStore
    let isActive: Bool
    let scrollRequest: Int
    let scrollTracker: TimelineScrollTracker
    let onToggle: (OrgItem) -> Void
    let onOpen: (OrgItem) -> Void
    let onShowInFile: (OrgItem) -> Void
    let onShowOverdue: () -> Void
    @ViewBuilder let row: (OrgItem) -> Row

    @State private var timelineAnchor = Date.now.startOfDay
    @State private var timeline: AgendaTimelineWindow = AgendaTimelineWindow(anchor: Date.now.startOfDay)

    private struct ScrollTarget: Equatable {
        let date: Date
        let request: Int
    }

    var body: some View {
        let todayKey = Date.now.orgendaDayKey
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: OrgendaSpacing.compactInset, pinnedViews: [.sectionHeaders]) {
                    ForEach(timeline.days) { day in
                        let dayItems = store.items(on: day.date, dayKey: day.key)
                        let dayJournal = store.journal(on: day.date, dayKey: day.key)
                        let isToday = day.key == todayKey
                        Section {
                            // A recurring item keeps its source ID across days.
                            // Give each day a layout boundary so LazyVStack does
                            // not flatten those occurrences into duplicate rows.
                            VStack(alignment: .leading, spacing: OrgendaSpacing.compactInset) {
                                AgendaDayContent(
                                    date: day.date,
                                    isToday: isToday,
                                    dayItems: dayItems,
                                    journalEntries: dayJournal,
                                    overdueCount: isToday ? store.overdueCount : 0,
                                    onToggle: onToggle,
                                    onOpen: onOpen,
                                    onShowInFile: onShowInFile,
                                    onShowOverdue: onShowOverdue,
                                    row: row
                                )
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        } header: {
                            AgendaDayHeader(date: day.date, count: dayItems.count)
                        }
                        .id(day.key)
                    }
                }
                .scrollTargetLayout()
                .padding(.bottom, OrgendaSpacing.scrollBottomInset)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .swipeActionsContainer()
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("orgenda.agenda.timeline")
            .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { visibleDayKeys in
                updateTopVisibleTimelineDay(from: visibleDayKeys)
            }
            .onScrollPhaseChange { _, phase in
                switch phase {
                case .tracking, .interacting, .decelerating:
                    scrollTracker.isScrolling = true
                    selectTopTimelineDay()
                case .idle:
                    selectTopTimelineDay()
                    scrollTracker.isScrolling = false
                case .animating:
                    scrollTracker.isScrolling = false
                @unknown default:
                    scrollTracker.isScrolling = false
                }
            }
            .onChange(of: timelineAnchor) { _, anchor in
                timeline = AgendaTimelineWindow(anchor: anchor)
            }
            .task(id: ScrollTarget(date: store.selectedDate, request: scrollRequest)) {
                let date = store.selectedDate
                // A scroll-derived selection must not trigger a scroll back
                // to the beginning of the day or interrupt deceleration.
                guard date != scrollTracker.scrollSelection else { return }
                scrollTracker.scrollSelection = nil
                scrollTracker.isScrolling = false
                if date < timelineAnchor.adding(days: -30) || date > timelineAnchor.adding(days: 365) {
                    timelineAnchor = date.startOfDay
                }
                // Let a new date range enter the layout before resolving its ID.
                await Task.yield()
                guard !Task.isCancelled, !scrollTracker.isScrolling else { return }
                let targetKey = date.orgendaDayKey
                if reduceMotion {
                    proxy.scrollTo(targetKey, anchor: .top)
                } else {
                    withAnimation(OrgendaMotion.animation(.content, reduceMotion: false)) {
                        proxy.scrollTo(targetKey, anchor: .top)
                    }
                }
            }
        }
    }

    private func updateTopVisibleTimelineDay(from visibleDayKeys: [String]) {
        // Pick the earliest visible day in O(V) via preindexed rank instead of O(396).
        var bestKey: String?
        var bestRank = Int.max
        for key in visibleDayKeys {
            if let rank = timeline.rankByKey[key], rank < bestRank {
                bestRank = rank
                bestKey = key
            }
        }
        scrollTracker.topVisibleDayKey = bestKey
        selectTopTimelineDay()
    }

    private func selectTopTimelineDay() {
        guard isActive, scrollTracker.isScrolling,
              let key = scrollTracker.topVisibleDayKey,
              let rank = timeline.rankByKey[key] else { return }
        let day = timeline.days[rank]
        guard day.date != store.selectedDate else { return }
        OrgendaMotion.withoutAnimation {
            scrollTracker.scrollSelection = day.date
            store.selectedDate = day.date
        }
    }

    private struct AgendaDay: Identifiable {
        let key: String
        let date: Date
        var id: String { key }
    }

    private struct AgendaTimelineWindow {
        let days: [AgendaDay]
        let rankByKey: [String: Int]

        init(anchor: Date) {
            let calendar = Calendar.autoupdatingCurrent
            var built: [AgendaDay] = []
            built.reserveCapacity(396)
            var ranks: [String: Int] = [:]
            ranks.reserveCapacity(396)
            for offset in -30...365 {
                let date = calendar.date(byAdding: .day, value: offset, to: anchor) ?? anchor
                let key = date.orgendaDayKey(in: calendar)
                ranks[key] = built.count
                built.append(AgendaDay(key: key, date: date))
            }
            self.days = built
            self.rankByKey = ranks
        }
    }
}

/// Keep the calendar's intrinsic height intact. A short tablet window scrolls
/// the whole layout instead of cutting the month off above a pinned timeline.
private struct AgendaCalendarTabletLayout<CalendarPanel: View, Detail: View>: View {
    let usesColumns: Bool
    let availableSize: CGSize
    @ViewBuilder let calendar: () -> CalendarPanel
    @ViewBuilder let detail: () -> Detail
    @State private var calendarHeight: CGFloat = 0

    var body: some View {
        // The density handle extends its touch target beyond its visible grip.
        // Keep that area clear of the agenda when the panels are stacked.
        let spacing: CGFloat = usesColumns ? 0 : OrgendaSpacing.pageMargin
        let layout = usesColumns
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 0))
            : AnyLayout(VStackLayout(spacing: spacing))
        let detailHeight = usesColumns
            ? max(availableSize.height, calendarHeight)
            : max(240, availableSize.height - calendarHeight - spacing)
        ScrollView {
            layout {
                calendar()
                    .frame(width: usesColumns ? min(max(availableSize.width * 0.38, 364), 400) : nil)
                    // The resize grip's hit target extends beyond its
                    // layout. Include that space in the outer scroll extent.
                    .padding(.bottom, OrgendaCalendarLayout.densityHandleHitSlop)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        calendarHeight = $0
                    }
                    .overlay(alignment: .trailing) {
                        if usesColumns {
                            Rectangle()
                                .fill(OrgendaTheme.separator)
                                .frame(width: 0.5)
                                .accessibilityHidden(true)
                        }
                    }

                // Leave a usable agenda viewport below the full calendar.
                detail()
                    .frame(maxWidth: .infinity)
                    .frame(height: detailHeight)
            }
            .frame(minHeight: availableSize.height, alignment: .top)
            .contentShape(Rectangle())
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}
