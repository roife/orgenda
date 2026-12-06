import SwiftUI

struct AgendaPerspectiveContent<Row: View>: View {
    @Environment(\.workspaceConfiguration) private var configuration
    let option: OrgAgendaPerspective
    let groups: [OrgAgendaGroup]
    let deadlines: [OrgItem]
    let overdue: [OrgItem]
    @ViewBuilder let row: (OrgItem) -> Row

    var body: some View {
        var dateGroups: [OrgAgendaGroup] = []
        var otherGroups: [OrgAgendaGroup] = []
        var hasGroupItems = false
        for group in groups where !group.items.isEmpty {
            hasGroupItems = true
            if group.isDateGroup {
                dateGroups.append(group)
            } else {
                otherGroups.append(group)
            }
        }
        let isEmpty = !hasGroupItems && deadlines.isEmpty && overdue.isEmpty

        return List {
            if !isEmpty {
                if option == .dashboard {
                    if !overdue.isEmpty {
                        configuredGroup(OrgAgendaGroup(title: String(localized: "Overdue"), items: overdue))
                    }
                    Text("Next 7 days")
                        .font(.headline)
                        .listRowInsets(.horizontal, OrgendaSpacing.pageMargin)
                        .listRowSeparator(.hidden)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("agenda.dashboard.dateScope")
                    if dateGroups.isEmpty {
                        Text("Nothing scheduled in the next 7 days.")
                            .foregroundStyle(.secondary)
                            .listRowInsets(.horizontal, OrgendaSpacing.pageMargin)
                            .listRowSeparator(.hidden)
                    }
                    ForEach(dateGroups) { configuredGroup($0) }
                    if !deadlines.isEmpty {
                        configuredGroup(OrgAgendaGroup(title: String(localized: "Deadlines · next \(configuration.reminders.deadlineWarningDays) days"), items: deadlines))
                    }
                    ForEach(otherGroups) { configuredGroup($0) }
                } else {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.items, content: row)
                        }
                        .listRowInsets(.horizontal, OrgendaSpacing.pageMargin)
                        .listSectionSeparator(.hidden)
                    }
                }
            }
        }
        .agendaListSurface()
        .overlay {
            if isEmpty {
                ContentUnavailableView(
                    option == .dashboard ? "No items in Dashboard" : "No items",
                    systemImage: option.symbol,
                    description: Text(option == .dashboard
                        ? "Scheduled items and open tasks will appear here."
                        : "Items in this view will appear here.")
                )
                .orgendaEmptyState()
            }
        }
        .accessibilityIdentifier("agenda.view.\(option.controlID)")
    }

    private func configuredGroup(_ group: OrgAgendaGroup) -> some View {
        Section {
            ForEach(group.items) { item in
                row(item)
                    .id("\(group.id):\(item.id)")
            }
        } header: {
            if group.state == nil {
                LabeledContent(group.title, value: "\(group.items.count)")
                    .accessibilityElement(children: .combine)
            }
        }
        .listRowInsets(.horizontal, OrgendaSpacing.pageMargin)
        .listSectionSeparator(.hidden)
        .id(group.id)
    }
}
