import SwiftUI

/// The grammar emits one paragraph node per source line. Group prose only
/// for presentation, retaining the original nodes and their editable ranges.
enum OrgPreviewParagraphs {
    static func group(_ nodes: [ParsedOrgNode]) -> [ParsedOrgNode] {
        var result: [ParsedOrgNode] = []
        var lines: [ParsedOrgNode] = []

        func appendParagraph() {
            guard let first = lines.first, let last = lines.last else { return }
            result.append(ParsedOrgNode(
                id: "paragraph:\(first.id):\(last.id)",
                type: "paragraph_group",
                text: lines.map(\.text).joined(),
                startByte: first.startByte,
                endByte: last.endByte,
                children: lines
            ))
            lines.removeAll(keepingCapacity: true)
        }

        for node in nodes {
            guard node.type == "paragraph" || node.type == "quote_line" else {
                appendParagraph()
                result.append(node)
                continue
            }
            if node.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                appendParagraph()
                result.append(ParsedOrgNode(
                    id: node.id, type: "blank_line", text: node.text,
                    startByte: node.startByte, endByte: node.endByte, children: []
                ))
            } else {
                if let last = lines.last, last.endByte != node.startByte {
                    appendParagraph()
                }
                lines.append(node)
            }
        }
        appendParagraph()
        return result
    }
}

struct OrgPreviewParagraph: View {
    @Environment(\.locale) private var locale
    let node: ParsedOrgNode
    let pendingReplacements: [String: PendingSourceReplacement]
    let onEdit: (ParsedOrgNode, OrgPlanningEntryDraft) -> Void

    @ViewBuilder
    var body: some View {
        let collectedTimestamps = collectTimestamps(in: node)
        if collectedTimestamps.count == 1, let timestamp = collectedTimestamps.first,
           node.text.trimmingCharacters(in: .whitespacesAndNewlines) == timestamp.text,
           let draft = draft(for: timestamp) {
            OrgPreviewPlanningEntryControl(
                entry: timestamp,
                draft: draft,
                isUpdating: pendingReplacements[timestamp.id] != nil,
                onEdit: { onEdit(timestamp, draft) }
            )
        } else {
            let fragments = linkedFragments(for: collectedTimestamps)
            let timestampsByStartByte = Dictionary(
                collectedTimestamps.map { ($0.startByte, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            Group {
                if fragments.count == 1, case .math(let expression) = fragments[0], expression.mode == .display {
                    OrgPreviewMathBlock(expression: expression)
                } else {
                    OrgPreviewRichText(fragments: fragments)
                }
            }
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .environment(\.openURL, OpenURLAction { url in
                    if OrgPreviewMarkup.externalURL(url.absoluteString) != nil { return .systemAction }
                    guard url.scheme == "orgenda-timestamp",
                          let startByte = Int(url.lastPathComponent),
                          let timestamp = timestampsByStartByte[startByte],
                          pendingReplacements[timestamp.id] == nil,
                          let draft = draft(for: timestamp) else { return .discarded }
                    onEdit(timestamp, draft)
                    return .handled
                })
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("org.preview.paragraph.\(node.startByte)")
        }
    }

    private func collectTimestamps(in root: ParsedOrgNode) -> [ParsedOrgNode] {
        var result: [ParsedOrgNode] = []
        func visit(_ current: ParsedOrgNode) {
            if ["timestamp_range", "timestamp", "active_timestamp", "inactive_timestamp"].contains(current.type) {
                result.append(current)
                return
            }
            for child in current.children { visit(child) }
        }
        visit(root)
        return result
    }

    private func draft(for timestamp: ParsedOrgNode) -> OrgPlanningEntryDraft? {
        OrgPlanningEntryDraft(timestampSource: pendingReplacements[timestamp.id]?.replacement ?? timestamp.text)
    }

    private func linkedFragments(for timestamps: [ParsedOrgNode]) -> [OrgPreviewInlineFragment] {
        guard !timestamps.isEmpty else {
            return OrgPreviewMarkup.fragments(node)
        }
        let timestampIDs = Set(timestamps.map(\.id))
        return OrgPreviewMarkup.fragments(node) { timestamp in
            guard timestampIDs.contains(timestamp.id) else { return nil }
            guard let draft = draft(for: timestamp) else { return AttributedString(timestamp.text) }
            let presentation = OrgPreviewDateText(draft: draft, locale: locale)
            var date = AttributedString(([presentation.date] + presentation.details).joined(separator: " · "))
            date.link = URL(string: "orgenda-timestamp://edit/\(timestamp.startByte)")
            return date
        }
    }

}
