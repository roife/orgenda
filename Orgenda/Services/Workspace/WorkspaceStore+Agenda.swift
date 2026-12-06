import Foundation

extension WorkspaceStore {
    var dashboardPerspectives: [OrgAgendaPerspective] {
        let views: [OrgAgendaPerspective] = [.dashboard, .overdue, .todos]
        let statuses = configuration.workflow.states.filter { !$0.isTerminal }.map { OrgAgendaPerspective.status($0) }
        return views + statuses
    }

    func agendaGroups(for perspective: OrgAgendaPerspective, now: Date = .now) -> [OrgAgendaGroup] {
        if case .status(let state) = perspective {
            let items = statusItems(for: state)
            return [OrgAgendaGroup(title: state.title, items: items, state: state)]
        }
        if perspective == .todos { return [OrgAgendaGroup(title: perspective.localizedName, items: openTodos)] }
        if perspective == .overdue { return [OrgAgendaGroup(title: perspective.localizedName, items: overdueItems)] }
        if perspective == .dashboard {
            let calendar = Calendar.autoupdatingCurrent
            let todayStart = calendar.startOfDay(for: now)
            let dates = (0..<7).map { offset -> OrgAgendaGroup in
                let date = calendar.date(byAdding: .day, value: offset, to: todayStart) ?? todayStart
                let key = date.orgendaDayKey(in: calendar)
                return OrgAgendaGroup(
                    title: OrgendaDatePresentation.relativeDate(date, relativeTo: now),
                    items: items(on: date, dayKey: key),
                    isDateGroup: true
                )
            }
            // Single-pass grouping of openTodos by state token (O(T) instead of O(S × T)).
            let todosByState = Dictionary(grouping: openTodos, by: \.state.rawValue)
            // A fixed dashboard follows the configured state sequence;
            // there is no separate user-programmable query/view system.
            return dates + configuration.workflow.states.filter { !$0.isTerminal }.map { state in
                OrgAgendaGroup(title: state.title, items: todosByState[state.rawValue] ?? [])
            }
        }
        return []
    }

    private func statusItems(for state: OrgWorkflowState) -> [OrgItem] {
        // Read `agendaItems` so SwiftUI registers observation.
        let source = agendaItems
        if let cached = statusGroupsCache[state.rawValue] { return cached }
        let sorted = source
            .filter { $0.isOpen && $0.hasWorkflowState && $0.state.rawValue == state.rawValue }
            .sorted {
                let lhs = $0.priority == .none ? "B" : $0.priority.rawValue
                let rhs = $1.priority == .none ? "B" : $1.priority.rawValue
                if lhs != rhs { return lhs < rhs }
                if $0.source.file != $1.source.file { return $0.source.file < $1.source.file }
                return $0.source.startByte < $1.source.startByte
            }
        statusGroupsCache[state.rawValue] = sorted
        return sorted
    }

    func groupedOpenTodos() -> [(String, [OrgItem])] {
        let todos = openTodos
        if let cached = groupedTodosCache { return cached }
        let grouped = Dictionary(grouping: todos, by: \.source.file)
            .sorted { $0.key < $1.key }
        groupedTodosCache = grouped
        return grouped
    }

    func groupedOverdueItems() -> [(Date, [OrgItem])] {
        let overdue = overdueItems
        if let cached = groupedOverdueCache { return cached }
        let calendar = Calendar.autoupdatingCurrent
        let grouped = Dictionary(grouping: overdue) { item in
            calendar.startOfDay(for: item.agendaDate ?? Date.distantPast)
        }.sorted { $0.key < $1.key }
        groupedOverdueCache = grouped
        return grouped
    }

    func upcomingDeadlines(now: Date = .now) -> [OrgItem] {
        let source = agendaItems
        let calendar = Calendar.autoupdatingCurrent
        let dayKey = now.orgendaDayKey(in: calendar)
        if let cached = upcomingDeadlinesCache, cached.dayKey == dayKey {
            return cached.items
        }
        let todayStart = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: configuration.reminders.deadlineWarningDays, to: todayStart) ?? todayStart
        let result = source.filter {
            guard $0.isOpen, let deadline = $0.deadline else { return false }
            let deadlineDay = calendar.startOfDay(for: deadline)
            return deadlineDay > todayStart && deadlineDay <= end
        }.sorted { $0.deadline! < $1.deadline! }
        upcomingDeadlinesCache = (dayKey, result)
        return result
    }
}
