import Foundation

struct SearchSuggestions {
    let scope: SearchScope
    let tags: [String]
    let isAvailable: Bool

    init(
        scope: SearchScope,
        items: [OrgItem],
        journalEntries: [JournalEntry],
        documents: [WorkspaceDocument]
    ) {
        self.scope = scope
        let computedTags: [String]
        if scope == .all || scope == .tasks || scope == .calendar {
            var counts: [String: Int] = [:]
            for item in items {
                switch scope {
                case .tasks:
                    guard item.kind == .task || item.kind == .project || item.kind == .habit else { continue }
                case .calendar:
                    guard item.agendaDate != nil else { continue }
                default:
                    break
                }
                for tag in item.tags {
                    counts[tag, default: 0] += 1
                }
            }
            computedTags = counts.sorted {
                $0.value == $1.value
                    ? $0.key.localizedStandardCompare($1.key) == .orderedAscending
                    : $0.value > $1.value
            }.prefix(8).map(\.key)
        } else {
            computedTags = []
        }
        self.tags = computedTags

        switch scope {
        case .all:
            self.isAvailable = !computedTags.isEmpty
                || !journalEntries.isEmpty
                || documents.contains { $0.kind != .folder }
        case .tasks, .calendar:
            self.isAvailable = !computedTags.isEmpty
        case .journal:
            self.isAvailable = !journalEntries.isEmpty
        case .files:
            self.isAvailable = documents.contains { $0.kind != .folder }
        case .settings:
            self.isAvailable = true
        }
    }
}
