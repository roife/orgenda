import SwiftUI

struct OrgendaCalendarDayGrid: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let dates: [Date]
    let month: Date
    let selectedDate: Date
    let isWeekLayout: Bool
    let allowsAdjacentMonthSelection: Bool
    let markedDates: Set<String>
    let selectionID: String
    let selectionNamespace: Namespace.ID
    let exposesAccessibility: Bool
    let accessibleDayDiameter: CGFloat
    let accessibleDateStripHeight: CGFloat
    @Binding var dropDate: Date?
    let onSelectDay: (Date) -> Void
    let onScheduleTask: ((OrgTaskTransfer, Date) -> Void)?

    private let calendar = Calendar.autoupdatingCurrent
    private static let columns = Array(repeating: GridItem(.flexible(), spacing: OrgendaSpacing.compactInset), count: 7)

    var body: some View {
        let monthParts = calendar.dateComponents([.era, .year, .month], from: month)
        let selectedParts = calendar.dateComponents([.era, .year, .month, .day], from: selectedDate)
        let todayParts = calendar.dateComponents([.era, .year, .month, .day], from: .now)
        let context = DayGridContext(
            monthEra: monthParts.era,
            monthYear: monthParts.year,
            monthNumber: monthParts.month,
            selectedEra: selectedParts.era,
            selectedYear: selectedParts.year,
            selectedMonth: selectedParts.month,
            selectedDay: selectedParts.day,
            todayEra: todayParts.era,
            todayYear: todayParts.year,
            todayMonth: todayParts.month,
            todayDay: todayParts.day
        )

        if dynamicTypeSize.isAccessibilitySize {
            dateStrip(context: context)
        } else {
            LazyVGrid(columns: Self.columns, spacing: isWeekLayout ? OrgendaSpacing.inlineGap : OrgendaCalendarLayout.monthRowSpacing) {
                ForEach(dates, id: \.self) { date in
                    dayCell(date, context: context)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: isWeekLayout ? nil : .infinity, alignment: .top)
            .frame(height: isWeekLayout ? OrgendaDateLayout.dayCellHeight : nil)
        }
    }

    // At accessibility sizes, scrolling gives dates enough room to use the
    // requested font size. Vertical paging still changes the week or month.
    private func dateStrip(context: DayGridContext) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: OrgendaSpacing.rowInset) {
                    ForEach(dates, id: \.self) { date in
                        let key = date.orgendaDayKey(in: calendar)
                        dayCell(date, dayKey: key, context: context)
                            .frame(width: accessibleDayDiameter + OrgendaSpacing.contentInset)
                            .id(key)
                    }
                }
                .padding(.vertical, OrgendaSpacing.compactInset)
            }
            .scrollIndicators(.hidden)
            .accessibilityHidden(!exposesAccessibility)
            .accessibilityIdentifier(exposesAccessibility
                ? "orgenda.calendar.dates"
                : "orgenda.calendar.dates.offscreen.\(month.orgendaDayKey(in: calendar))")
            .onChange(of: selectedDate, initial: true) { _, date in
                proxy.scrollTo(date.orgendaDayKey(in: calendar), anchor: .center)
            }
        }
        .frame(height: accessibleDateStripHeight)
        .accessibilityHidden(!exposesAccessibility)
    }

    @ViewBuilder
    private func dayCell(_ date: Date, dayKey: String? = nil, context: DayGridContext) -> some View {
        let parts = calendar.dateComponents([.era, .year, .month, .day, .weekday], from: date)
        let inVisibleMonth = parts.era == context.monthEra
            && parts.year == context.monthYear
            && parts.month == context.monthNumber
        let inSelectionScope = allowsAdjacentMonthSelection || inVisibleMonth
        let selected = inSelectionScope
            && parts.era == context.selectedEra
            && parts.year == context.selectedYear
            && parts.month == context.selectedMonth
            && parts.day == context.selectedDay
        let isTodayDate = parts.era == context.todayEra
            && parts.year == context.todayYear
            && parts.month == context.todayMonth
            && parts.day == context.todayDay
        let today = inSelectionScope && isTodayDate
        let key = dayKey ?? date.orgendaDayKey(in: calendar)
        let isMarked = markedDates.contains(key)
        let weekday = parts.weekday ?? 0
        let isWeekend = weekday == 1 || weekday == 7
        let isTargeted = dropDate == date

        let button = OrgendaDateButton(
            date: date,
            dayNumber: parts.day ?? 1,
            isWeekend: isWeekend,
            isSelected: selected,
            isToday: today,
            isDimmed: !inVisibleMonth,
            showsWeekday: dynamicTypeSize.isAccessibilitySize,
            scalesForAccessibility: true,
            eventMarker: isMarked,
            selection: .init(id: selectionID, namespace: selectionNamespace)
        ) {
            onSelectDay(date)
        }
        .equatable()
        .accessibilityValue(dayAccessibilityValue(isToday: isTodayDate, isMarked: isMarked))
        .accessibilityHidden(!exposesAccessibility)
        .accessibilityIdentifier("orgenda.calendar.day.\(key)")
        .overlay {
            if isTargeted {
                OrgendaCorners.standard.stroke(OrgendaTheme.accent, lineWidth: 3)
                    .background(OrgendaTheme.tintedBackground(OrgendaTheme.accent), in: OrgendaCorners.standard)
                    .allowsHitTesting(false)
            }
        }

        if let onScheduleTask, exposesAccessibility {
            button.dropDestination(for: OrgTaskTransfer.self) { tasks, _ in
                dropDate = nil
                guard tasks.count == 1 else { return false }
                onScheduleTask(tasks[0], date)
                return true
            } isTargeted: { targeted in
                if targeted { dropDate = date }
                else if dropDate == date { dropDate = nil }
            }
        } else {
            button
        }
    }

    private func dayAccessibilityValue(isToday: Bool, isMarked: Bool) -> String {
        switch (isToday, isMarked) {
        case (true, true): return String(localized: "Today") + ", " + String(localized: "Has scheduled items")
        case (true, false): return String(localized: "Today")
        case (false, true): return String(localized: "Has scheduled items")
        case (false, false): return ""
        }
    }

    private struct DayGridContext {
        let monthEra: Int?
        let monthYear: Int?
        let monthNumber: Int?
        let selectedEra: Int?
        let selectedYear: Int?
        let selectedMonth: Int?
        let selectedDay: Int?
        let todayEra: Int?
        let todayYear: Int?
        let todayMonth: Int?
        let todayDay: Int?
    }
}
