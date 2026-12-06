import SwiftUI

struct AgendaDayContent<Row: View>: View {
    let date: Date
    var isToday: Bool? = nil
    let dayItems: [OrgItem]
    let journalEntries: [JournalEntry]
    let overdueCount: Int
    let onToggle: (OrgItem) -> Void
    let onOpen: (OrgItem) -> Void
    let onShowInFile: (OrgItem) -> Void
    let onShowOverdue: () -> Void
    @ViewBuilder let row: (OrgItem) -> Row

    @ViewBuilder
    var body: some View {
        let partitioned = Self.partition(dayItems)
        let isTodayDay = isToday ?? Calendar.autoupdatingCurrent.isDateInToday(date)
        if isTodayDay, overdueCount > 0 {
            Button(action: onShowOverdue) {
                Text("\(overdueCount) overdue")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OrgendaTheme.overdue)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, OrgendaSpacing.rowInset)
                    .padding(.vertical, OrgendaSpacing.compactInset)
                    .background(OrgendaTheme.tintedBackground(OrgendaTheme.overdue),
                                in: OrgendaCorners.standard)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("agenda.showOverdue")
            .padding(.horizontal, OrgendaSpacing.pageMargin)
        }

        ForEach(partitioned.allDayEvents) { item in
            AgendaAllDayEventRow(
                item: item,
                onToggle: { onToggle(item) },
                onOpen: { onOpen(item) },
                onShowInFile: { onShowInFile(item) }
            )
        }

        if dayItems.isEmpty && journalEntries.isEmpty {
            Text("No scheduled items")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, OrgendaSpacing.pageMargin)
                .padding(.vertical, OrgendaSpacing.rowInset)
        } else {
            ForEach(partitioned.regularItems) { item in
                row(item)
                    .padding(.horizontal, OrgendaSpacing.pageMargin)
            }
        }

        if !journalEntries.isEmpty {
            JournalDayContent(entries: journalEntries)
                .padding(.horizontal, OrgendaSpacing.pageMargin)
                .padding(.top, dayItems.isEmpty ? 0 : OrgendaSpacing.rowInset)
        }
    }

    private static func partition(_ items: [OrgItem]) -> (allDayEvents: [OrgItem], regularItems: [OrgItem]) {
        var allDay: [OrgItem] = []
        var regular: [OrgItem] = []
        regular.reserveCapacity(items.count)
        for item in items {
            if item.kind == .event && !item.hasTime {
                allDay.append(item)
            } else {
                regular.append(item)
            }
        }
        return (allDay, regular)
    }
}

private struct AgendaAllDayEventRow: View {
    let item: OrgItem
    let onToggle: () -> Void
    let onOpen: () -> Void
    let onShowInFile: () -> Void

    var body: some View {
        HStack(spacing: OrgendaSpacing.textGap) {
            if item.canComplete {
                Button(action: onToggle) {
                    Group {
                        if item.hasWorkflowState {
                            OrgWorkflowIcon(item.state)
                        } else {
                            Image(systemName: "checkmark.circle")
                                .foregroundStyle(OrgendaTheme.accentText)
                        }
                    }
                    .font(.system(size: 21, weight: .medium))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Complete this occurrence")
                .accessibilityValue(item.hasWorkflowState ? "\(item.title), \(item.state.title)" : item.title)
                .accessibilityHint("Record completion and advance to the next occurrence")
                .accessibilityIdentifier("agenda.item.complete.\(item.id)")
            }
            Button(action: onOpen) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(item.hasWorkflowState ? item.workflowTitleColor : OrgendaTheme.accentText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, OrgendaSpacing.rowInset)
                    .padding(.vertical, OrgendaSpacing.compactInset)
                    .background(item.hasWorkflowState ? OrgendaTheme.tintedBackground(item.workflowTitleColor) : OrgendaTheme.accentSoft,
                                in: OrgendaCorners.standard)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
        .padding(.leading, item.canComplete ? -OrgendaSpacing.rowInset : 0)
        .buttonStyle(.plain)
        .contextMenu {
            if item.canComplete {
                Button("Complete this occurrence", systemImage: "checkmark.circle", action: onToggle)
                    .accessibilityIdentifier("agenda.item.completeOccurrence")
            }
            Button("Edit", systemImage: "pencil", action: onOpen)
            Button("Show in File", systemImage: "doc.text.magnifyingglass", action: onShowInFile)
                .accessibilityIdentifier("agenda.item.showInFile")
        } preview: {
            OrgItemContextPreview(item: item)
        }
        .accessibilityAction(named: "Show in File", onShowInFile)
        .padding(.horizontal, OrgendaSpacing.pageMargin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
