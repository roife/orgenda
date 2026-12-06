import SwiftUI

struct PendingSourceReplacement {
    let startByte: Int
    let expected: String
    let replacement: String
}

/// Bundles interactive callbacks threaded from `InteractiveOrgPreview` through
/// `OrgPreviewContent` and `OrgPreviewRowView`.
struct OrgPreviewActions {
    let onToggleHeading: (String) -> Void
    let onEditHeading: (ParsedOrgNode) -> Void
    let onCycleTODO: (ParsedOrgNode) -> Void
    let onSetTODO: (ParsedOrgNode, OrgWorkflowState) -> Void
    let onToggleCheckbox: (ParsedOrgNode) -> Void
    let onEditPlanning: (ParsedOrgNode, OrgPlanningEntryDraft) -> Void
    let onBeginDrag: (String) -> String?
    let onEndDrag: () -> Void
    let onMoveHeading: (String, String, OrgHeadingPlacement) -> Bool
    let onRowGeometryChange: (OrgPreviewRow, CGRect?) -> Void
}

struct OrgPreviewContent: View {
    let rows: [OrgPreviewRow]
    @Binding var collapsedHeadingIDs: Set<String>
    let pendingReplacements: [String: PendingSourceReplacement]
    let drag: OrgHeadingDrag?
    @Binding var dropTarget: OrgHeadingDrop?
    let actions: OrgPreviewActions

    var body: some View {
        let visibleRows = collapsedHeadingIDs.isEmpty
            ? rows.filter { $0.node.type != "blank_line" }
            : rows.filter {
                $0.node.type != "blank_line" && $0.parentHeadingIDs.allSatisfy {
                    !collapsedHeadingIDs.contains($0)
                }
            }
        let firstVisibleID = visibleRows.first?.id
        let targetRow = dropTarget.flatMap { target in rows.first { $0.id == target.headingID } }
        let afterTargetID = dropTarget.flatMap { target in
            visibleRows.last { row in
                (row.id == target.headingID || row.parentHeadingIDs.contains(target.headingID))
                    && row.id != drag?.headingID
                    && !(drag.map { row.parentHeadingIDs.contains($0.headingID) } ?? false)
            }?.id
        }
        LazyVStack(alignment: .leading, spacing: OrgendaSpacing.compactInset) {
            ForEach(visibleRows) { row in
                OrgPreviewRowView(
                    row: row,
                    isCollapsed: collapsedHeadingIDs.contains(row.id),
                    pendingReplacements: pendingReplacements,
                    actions: actions,
                    canDrag: true
                )
                .modifier(OrgHeadingDropModifier(
                    headingID: row.headingLevel == nil ? nil : row.id,
                    parentHeadingIDs: row.parentHeadingIDs, drag: drag, target: $dropTarget,
                    onMove: { target, placement in
                        guard let drag else { return false }
                        return actions.onMoveHeading(drag.headingID, target, placement)
                    }
                ))
                .accessibilityActions {
                    if row.headingLevel != nil {
                        if let previousSiblingID = row.previousSiblingID {
                            Button("Move up") { _ = actions.onMoveHeading(row.id, previousSiblingID, .before) }
                            Button("Indent") { _ = actions.onMoveHeading(row.id, previousSiblingID, .child) }
                        }
                        if let nextSiblingID = row.nextSiblingID {
                            Button("Move down") { _ = actions.onMoveHeading(row.id, nextSiblingID, .after) }
                        }
                        if let parentID = row.parentHeadingIDs.last {
                            Button("Outdent") { _ = actions.onMoveHeading(row.id, parentID, .after) }
                        }
                    }
                }
                .opacity(drag.map { row.id == $0.headingID || row.parentHeadingIDs.contains($0.headingID) } == true ? 0.4 : 1)
                .padding(.leading, row.indentation)
                .padding(.top, row.id == firstVisibleID ? 0 : row.spacingBefore)
                .background {
                    if dropTarget?.placement == .child && row.id == dropTarget?.headingID {
                        OrgendaCorners.standard
                            .fill(OrgendaTheme.dropTargetBackground)
                            .overlay {
                                OrgendaCorners.standard
                                    .strokeBorder(OrgendaTheme.dropTargetBorder, lineWidth: 1)
                            }
                            .padding(.leading, row.indentation)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: dropTarget?.placement == .before ? .top : .bottom) {
                    if let target = dropTarget,
                       (target.placement == .before && row.id == target.headingID)
                        || (target.placement != .before && row.id == afterTargetID) {
                        Rectangle()
                            .fill(OrgendaTheme.accentText)
                            .frame(height: 2)
                            .padding(.leading, (targetRow?.indentation ?? 0)
                                + (target.placement == .child ? 12 : 0))
                            .allowsHitTesting(false)
                    }
                }
                .transition(.opacity)
                .onGeometryChange(for: CGRect.self) { geometry in
                    geometry.frame(in: .named("org.preview.content"))
                } action: { frame in
                    actions.onRowGeometryChange(row, frame)
                }
                .onDisappear { actions.onRowGeometryChange(row, nil) }
                .id(row.id)
            }
        }
        .lineSpacing(OrgendaSpacing.inlineGap)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(OrgendaSpacing.documentInsets)
        .frame(maxWidth: 900, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
        .coordinateSpace(name: "org.preview.content")
    }
}

private struct OrgPreviewRowView: View {
    let row: OrgPreviewRow
    let isCollapsed: Bool
    let pendingReplacements: [String: PendingSourceReplacement]
    let actions: OrgPreviewActions
    let canDrag: Bool

    @ViewBuilder
    var body: some View {
        switch row.node.type {
        case "heading":
            OrgPreviewHeading(
                node: row.node,
                level: row.headingLevel ?? 1,
                canCollapse: row.hasDescendants,
                isCollapsed: isCollapsed,
                todoOverride: row.node.todoNode.flatMap { pendingReplacements[$0.id]?.replacement },
                isTODOUpdating: row.node.todoNode.map { pendingReplacements[$0.id] != nil } ?? false,
                onToggleDisclosure: { actions.onToggleHeading(row.id) },
                onEdit: { actions.onEditHeading(row.node) },
                onCycleTODO: actions.onCycleTODO,
                onSetTODO: actions.onSetTODO,
                onBeginDrag: { canDrag ? actions.onBeginDrag(row.id) : nil },
                onEndDrag: actions.onEndDrag
            )
        case "list_item":
            OrgPreviewListItem(
                node: row.node,
                checkboxOverride: row.node.checkboxNode.flatMap { pendingReplacements[$0.id]?.replacement },
                isCheckboxUpdating: row.node.checkboxNode.map { pendingReplacements[$0.id] != nil } ?? false,
                onToggleCheckbox: actions.onToggleCheckbox
            )
        case "table":
            OrgPreviewTable(node: row.node)
        case "source_block", "example_block", "export_block", "fixed_width":
            OrgPreviewSourceBlock(node: row.node)
        case "custom_block":
            customBlock
        case "quote_block":
            OrgPreviewQuote(node: row.node)
        case "verse_block", "center_block", "dynamic_block":
            OrgPreviewTextBlock(node: row.node)
        case "horizontal_rule":
            Divider().padding(.vertical, OrgendaSpacing.compactInset)
        case "clock":
            OrgPreviewClock(node: row.node)
        case "planning":
            OrgPreviewPlanning(
                node: row.node,
                pendingReplacements: pendingReplacements,
                onEdit: actions.onEditPlanning
            )
        case "paragraph", "paragraph_group":
            OrgPreviewParagraph(
                node: row.node,
                pendingReplacements: pendingReplacements,
                onEdit: actions.onEditPlanning
            )
        case "latex_block":
            OrgPreviewMathBlock(expression: OrgMathExpression(row.node))
                .accessibilityIdentifier("org.preview.math.\(row.node.startByte)")
        case "property_drawer", "drawer":
            OrgPreviewDrawer(node: row.node)
        case "comment", "comment_block":
            OrgPreviewComment(node: row.node)
        case "footnote_definition":
            OrgPreviewRichText(fragments: OrgPreviewMarkup.fragments(row.node), textStyle: .footnote)
                .font(.footnote)
                .textSelection(.enabled)
        case "keyword":
            OrgPreviewKeyword(node: row.node)
        default:
            OrgPreviewSearchText(row.node.text.trimmingCharacters(in: .newlines))
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    private var customBlock: some View {
        let contents = row.node.children.filter { !["custom_block_begin", "custom_block_end"].contains($0.type) }
        let children = OrgPreviewOutline.rows(from: contents)
            .filter { $0.node.type != "blank_line" }
        let title = row.node.child(ofType: "custom_block_begin")?.text
            .trimmingCharacters(in: .whitespaces).dropFirst("#+BEGIN_".count) ?? ""
        return VStack(alignment: .leading, spacing: OrgendaSpacing.compactInset) {
            OrgPreviewSearchText(String(title))
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            ForEach(children) { child in
                OrgPreviewRowView(
                    row: child,
                    isCollapsed: false,
                    pendingReplacements: pendingReplacements,
                    actions: actions,
                    canDrag: false
                )
                .padding(.top, child.id == children.first?.id ? 0 : child.spacingBefore)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(OrgendaSpacing.contentInset)
        .background(OrgendaTheme.quaternaryFill, in: OrgendaCorners.standard)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("org.preview.custom-block.\(row.node.startByte)")
    }
}
