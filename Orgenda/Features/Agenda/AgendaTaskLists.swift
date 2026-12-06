import SwiftUI

struct AgendaTodoList<Row: View>: View {
    let groupedItems: [(String, [OrgItem])]
    @ViewBuilder let row: (OrgItem) -> Row

    var body: some View {
        AgendaGroupedList(
            groups: groupedItems,
            emptyTitle: "No open tasks",
            emptyDescription: "Tasks without a schedule appear here.",
            accessibilityID: "agenda.view.todos",
            header: { file in
                Label(file.replacingOccurrences(of: ".org", with: "").capitalized, systemImage: "doc.text")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            },
            row: row
        )
    }
}

struct AgendaOverdueList<Row: View>: View {
    let groupedItems: [(Date, [OrgItem])]
    @ViewBuilder let row: (OrgItem) -> Row

    var body: some View {
        AgendaGroupedList(
            groups: groupedItems,
            emptyTitle: "Nothing overdue",
            emptyDescription: "Open items past their scheduled or deadline date appear here.",
            accessibilityID: "agenda.view.overdue",
            header: { day in
                Label(OrgendaDatePresentation.relativeDate(day), systemImage: "calendar.badge.exclamationmark")
                    .foregroundStyle(OrgendaTheme.overdue)
            },
            row: row
        )
    }
}

private struct AgendaGroupedList<Key: Hashable, Header: View, Row: View>: View {
    let groups: [(Key, [OrgItem])]
    let emptyTitle: LocalizedStringKey
    let emptyDescription: LocalizedStringKey
    let accessibilityID: String
    @ViewBuilder let header: (Key) -> Header
    @ViewBuilder let row: (OrgItem) -> Row

    var body: some View {
        List {
            if !groups.isEmpty {
                ForEach(groups, id: \.0) { key, items in
                    Section {
                        ForEach(items, content: row)
                    } header: {
                        header(key)
                    }
                    .listRowInsets(.horizontal, OrgendaSpacing.pageMargin)
                    .listSectionSeparator(.hidden)
                }
            }
        }
        .agendaListSurface()
        .overlay {
            if groups.isEmpty {
                ContentUnavailableView(emptyTitle, systemImage: "checkmark.circle", description: Text(emptyDescription))
                    .orgendaEmptyState()
            }
        }
        .accessibilityIdentifier(accessibilityID)
    }
}

extension View {
    func agendaListSurface() -> some View {
        listStyle(.plain)
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .listSectionSpacing(OrgendaSpacing.rowInset)
            .textCase(nil)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: [.top, .bottom])
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
    }
}
