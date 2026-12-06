import Foundation
import OrgTreeSitter

struct ParsedOrgNode: Identifiable, Hashable, Sendable {
    var id: String
    let type: String
    let text: String
    let startByte: Int
    let endByte: Int
    let children: [ParsedOrgNode]
}

extension ParsedOrgNode {
    func shifted(by delta: Int) -> ParsedOrgNode {
        guard delta != 0 else { return self }
        return ParsedOrgNode(id: id, type: type, text: text, startByte: startByte + delta,
                             endByte: endByte + delta, children: children.map { $0.shifted(by: delta) })
    }

    init(_ node: OrgSyntaxNode, path: String) {
        self.init(
            id: "\(path):\(node.startByte):\(node.endByte):\(node.type)",
            type: node.type, text: node.text,
            startByte: Int(node.startByte), endByte: Int(node.endByte),
            children: node.namedChildren.map { ParsedOrgNode($0, path: path) }
        )
    }

    func child(ofType type: String) -> ParsedOrgNode? {
        children.first { $0.type == type }
    }

    var todoNode: ParsedOrgNode? { child(ofType: "todo_keyword") }
    var checkboxNode: ParsedOrgNode? { child(ofType: "checkbox") }

    /// Leading heading stars count (`*` = 1, `**` = 2, ...).
    var headingLevel: Int {
        var count = 0
        for byte in text.utf8 {
            if byte == 42 { count += 1 } else { break }
        }
        return count
    }

    /// Tags extracted from a heading's `tag_list` child.
    var parsedTags: [String] {
        guard let raw = child(ofType: "tag_list")?.text else { return [] }
        return raw.split(separator: ":")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Uppercased property dictionary from a `property_drawer` node.
    var parsedProperties: [String: String] {
        children.reduce(into: [String: String]()) { result, property in
            guard property.type == "property",
                  let name = property.child(ofType: "property_name")?.text else { return }
            result[name.uppercased()] = property.child(ofType: "property_value")?.text
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
    }

    var descendantsByID: [String: ParsedOrgNode] {
        var result: [String: ParsedOrgNode] = [:]
        func collect(_ node: ParsedOrgNode) {
            if result[node.id] == nil { result[node.id] = node }
            for child in node.children { collect(child) }
        }
        collect(self)
        return result
    }
}

struct IndexedOrgHeading: Hashable, Sendable {
    let title: String
    let state: OrgWorkflowState?
    let priority: OrgPriority
    let tags: [String]
    let scheduled: Date?
    let deadline: Date?
    let closed: Date?
    var eventDate: Date? = nil
    let hasTime: Bool
    let recurrence: String?
    let body: String
    var source: SourceLocation
    var durationMinutes: Int = 30
    var properties: [String: String] = [:]

    var kind: OrgItemKind {
        if tags.contains("project") { return .project }
        if tags.contains("habit") || properties["STYLE"]?.lowercased() == "habit" { return .habit }
        if state == nil, scheduled != nil || deadline != nil || eventDate != nil { return .event }
        if tags.contains("note") { return .note }
        return .task
    }

    func makeItem(
        id: UUID,
        defaultState: OrgWorkflowState,
        habitHistory: [Date] = []
    ) -> OrgItem {
        OrgItem(
            id: id,
            title: title,
            state: state ?? defaultState,
            kind: tags.contains("event") ? .event
                : (tags.contains("note") ? .note : kind),
            priority: priority,
            tags: tags,
            scheduled: scheduled,
            deadline: deadline,
            closed: closed,
            eventDate: eventDate,
            hasTime: hasTime,
            durationMinutes: durationMinutes,
            recurrence: recurrence,
            body: body,
            source: source,
            habitHistory: habitHistory,
            properties: properties,
            hasWorkflowState: state != nil
        )
    }
}

struct ParsedOrgDocument: Identifiable, Hashable, Sendable {
    var id: String { path }
    let path: String
    let root: ParsedOrgNode
    let headings: [IndexedOrgHeading]
    let journalEntries: [JournalEntry]
    let hasError: Bool
    let workflow: WorkspaceConfiguration.Workflow

    init(
        path: String,
        root: ParsedOrgNode,
        headings: [IndexedOrgHeading],
        hasError: Bool,
        journalEntries: [JournalEntry] = [],
        workflow: WorkspaceConfiguration.Workflow = .standard
    ) {
        self.path = path
        self.root = root
        self.headings = headings
        self.journalEntries = journalEntries
        self.hasError = hasError
        self.workflow = workflow
    }
}
