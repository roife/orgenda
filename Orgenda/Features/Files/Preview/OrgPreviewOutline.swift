import SwiftUI

struct OrgPreviewRow: Identifiable {
    let node: ParsedOrgNode
    let parentHeadingIDs: [String]
    let headingLevel: Int?
    let parentHeadingLevel: Int?
    var hasDescendants: Bool
    var previousSiblingID: String? = nil
    var nextSiblingID: String? = nil

    var id: String { node.id }

    var indentation: CGFloat {
        if let headingLevel {
            return CGFloat(max(headingLevel - 1, 0)) * 12
        }
        guard let parentHeadingLevel else { return 0 }
        return CGFloat(max(parentHeadingLevel - 1, 0)) * 12 + 14
    }

    var spacingBefore: CGFloat {
        switch node.type {
        case "heading": headingLevel == 1 ? OrgendaSpacing.contentInset : OrgendaSpacing.inlineGap
        case "property_drawer", "drawer", "planning": 0
        case "list_item": 0
        case "paragraph_group": OrgendaSpacing.contentInset
        default: OrgendaSpacing.compactInset
        }
    }
}

enum OrgPreviewOutline {
    private struct HeadingAncestor {
        let id: String
        let level: Int
        let rowIndex: Int
    }

    /// Reuse paragraph grouping per heading section. Ancestor paths
    /// are still recomputed because a heading-level change affects later sections.
    struct Cache {
        private struct Section {
            let source: [ParsedOrgNode]
            let grouped: [ParsedOrgNode]
        }
        private var sections: [String: Section] = [:]

        mutating func rows(from nodes: [ParsedOrgNode]) -> [OrgPreviewRow] {
            var parts: [[ParsedOrgNode]] = []
            for node in nodes {
                if parts.isEmpty || node.type == "heading" { parts.append([]) }
                parts[parts.count - 1].append(node)
            }
            var next: [String: Section] = [:]
            next.reserveCapacity(parts.count)
            var prepared: [ParsedOrgNode] = []
            prepared.reserveCapacity(nodes.count)
            for part in parts {
                let first = part[0]
                let grouped: [ParsedOrgNode]
                if let old = sections[first.id] {
                    let delta = first.startByte - old.source[0].startByte
                    let unchanged = old.source.elementsEqual(part) { before, after in
                        before.id == after.id && before.startByte + delta == after.startByte
                            && before.text.utf8.elementsEqual(after.text.utf8)
                    }
                    grouped = unchanged ? old.grouped.map { $0.shifted(by: delta) } : prepare(part)
                } else { grouped = prepare(part) }
                next[first.id] = Section(source: part, grouped: grouped)
                prepared.append(contentsOf: grouped)
            }
            sections = next
            return layout(prepared)
        }
    }

    static func rows(from nodes: [ParsedOrgNode]) -> [OrgPreviewRow] {
        layout(prepare(nodes))
    }

    private static func prepare(_ nodes: [ParsedOrgNode]) -> [ParsedOrgNode] {
        OrgPreviewParagraphs.group(presentationOrder(nodes))
    }

    private struct SiblingKey: Hashable {
        let level: Int
        let parentID: String?
    }

    private static func layout(_ nodes: [ParsedOrgNode]) -> [OrgPreviewRow] {
        var rows: [OrgPreviewRow] = []
        rows.reserveCapacity(nodes.count)
        var ancestors: [HeadingAncestor] = []
        var ancestorIDs: [String] = []
        var lastSiblingIndex: [SiblingKey: Int] = [:]

        for node in nodes {
            if node.type == "heading" {
                let level = max(1, node.headingLevel)
                while let last = ancestors.last, last.level >= level {
                    ancestors.removeLast()
                    ancestorIDs.removeLast()
                }
                if let parent = ancestors.last {
                    rows[parent.rowIndex].hasDescendants = true
                }
                let rowIndex = rows.count
                let siblingKey = SiblingKey(level: level, parentID: ancestors.last?.id)
                let prevIndex = lastSiblingIndex[siblingKey]
                let prevID = prevIndex.map { rows[$0].id }
                if let prevIndex {
                    rows[prevIndex].nextSiblingID = node.id
                }
                lastSiblingIndex[siblingKey] = rowIndex
                rows.append(
                    OrgPreviewRow(
                        node: node,
                        parentHeadingIDs: ancestorIDs,
                        headingLevel: level,
                        parentHeadingLevel: ancestors.last?.level,
                        hasDescendants: false,
                        previousSiblingID: prevID,
                        nextSiblingID: nil
                    )
                )
                ancestors.append(HeadingAncestor(id: node.id, level: level, rowIndex: rowIndex))
                ancestorIDs.append(node.id)
                continue
            }

            if let parent = ancestors.last {
                rows[parent.rowIndex].hasDescendants = true
            }
            let parentLevel = ancestors.last?.level
            if node.type == "list" {
                for item in node.children {
                    rows.append(
                        OrgPreviewRow(
                            node: item,
                            parentHeadingIDs: ancestorIDs,
                            headingLevel: nil,
                            parentHeadingLevel: parentLevel,
                            hasDescendants: false
                        )
                    )
                }
            } else {
                rows.append(
                    OrgPreviewRow(
                        node: node,
                        parentHeadingIDs: ancestorIDs,
                        headingLevel: nil,
                        parentHeadingLevel: parentLevel,
                        hasDescendants: false
                    )
                )
            }
        }

        return rows
    }

    /// Org places planning lines before property drawers in source. In preview,
    /// keep the compact drawers together directly below the heading and show
    /// the more prominent dates beneath them.
    private static func presentationOrder(_ nodes: [ParsedOrgNode]) -> [ParsedOrgNode] {
        var ordered: [ParsedOrgNode] = []
        ordered.reserveCapacity(nodes.count)
        var index = nodes.startIndex

        while index < nodes.endIndex {
            let node = nodes[index]
            ordered.append(node)
            index += 1

            guard node.type == "heading" else { continue }

            let metadataStart = index
            while index < nodes.endIndex, isHeadingMetadata(nodes[index]) {
                index += 1
            }
            let metadata = nodes[metadataStart..<index]
            ordered.append(contentsOf: metadata.filter(isDrawer))
            ordered.append(contentsOf: metadata.filter { $0.type == "planning" })
            ordered.append(contentsOf: metadata.filter { $0.type == "blank_line" })
        }

        return ordered
    }

    private static func isHeadingMetadata(_ node: ParsedOrgNode) -> Bool {
        isDrawer(node) || node.type == "planning" || node.type == "blank_line"
    }

    private static func isDrawer(_ node: ParsedOrgNode) -> Bool {
        node.type == "property_drawer" || node.type == "drawer"
    }
}
