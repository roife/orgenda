import SwiftUI

struct OrgPreviewHeading: View {
    @Environment(\.orgWorkflow) private var workflow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let node: ParsedOrgNode
    let level: Int
    let canCollapse: Bool
    let isCollapsed: Bool
    let todoOverride: String?
    let isTODOUpdating: Bool
    let onToggleDisclosure: () -> Void
    let onEdit: () -> Void
    let onCycleTODO: (ParsedOrgNode) -> Void
    let onSetTODO: (ParsedOrgNode, OrgWorkflowState) -> Void
    let onBeginDrag: () -> String?
    let onEndDrag: () -> Void

    private static let priorityTrimSet = CharacterSet(charactersIn: "[#]")

    var body: some View {
        // Compute inline markup, plain title, tags, and priority once per body pass
        // instead of re-parsing 6× across subviews and accessibility modifiers.
        let presentation = HeadingPresentation(node: node, todoOverride: todoOverride, workflow: workflow)
        HStack(alignment: .previewHeadingFirstLineCenter, spacing: OrgendaSpacing.textGap) {
            disclosureControl(title: presentation.plainTitle)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .previewHeadingFirstLineCenter, spacing: OrgendaSpacing.compactInset) {
                    if let todoNode = node.todoNode {
                        todoControl(todoNode, title: presentation.plainTitle)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    OrgPreviewRichText(fragments: presentation.titleFragments, textStyle: titleTextStyle)
                        .font(headingFont)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .alignmentGuide(.previewHeadingFirstLineCenter) { dimensions in
                            // Remove the distance between baselines to measure
                            // one line, rather than centering against all lines.
                            (dimensions.height - dimensions[.lastTextBaseline]
                                + dimensions[.firstTextBaseline]) / 2
                        }
                        .contentShape(Rectangle())
                        .accessibilityAction(named: Text("Edit \(presentation.plainTitle)"), onEdit)
                        .accessibilityIdentifier("org.preview.heading.title.\(node.startByte)")
                        .background {
                            GeometryReader { geometry in
                                Color.clear.preference(
                                    key: OrgHeadingTitleBounds.self,
                                    value: geometry.frame(in: .named(node.id))
                                )
                            }
                        }
                        .onTapGesture {
                            if !presentation.titleContainsImage { onEdit() }
                        }
                        .modifier(OrgHeadingDragSource(
                            headingID: node.id, onBegin: onBeginDrag, onEnd: onEndDrag,
                            isEnabled: !presentation.titleContainsImage
                        ))
                }
                .padding(.top, node.todoNode == nil ? OrgendaSpacing.rowInset : 0)
                if presentation.priority != nil || !presentation.tags.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: OrgendaSpacing.rowInset) {
                            priorityBadge(presentation.priority)
                            tagText(presentation.tags).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            priorityBadge(presentation.priority)
                            tagText(presentation.tags)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, level == 1 ? 0 : -OrgendaSpacing.rowInset)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("org.preview.heading.\(node.startByte)")
    }

    @ViewBuilder
    private func tagText(_ tags: [String]) -> some View {
        if !tags.isEmpty {
            OrgPreviewSearchText(tags.map { "#\($0)" }.joined(separator: "  "))
                .font(.subheadline)
                .foregroundStyle(OrgendaTheme.previewMetadata)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("org.preview.tags.\(node.startByte)")
        }
    }

    @ViewBuilder
    private func priorityBadge(_ priority: String?) -> some View {
        if let priority {
            OrgPreviewSearchText(priority)
                .font(.caption.weight(.medium))
                .foregroundStyle(OrgendaTheme.previewMetadata)
                .padding(OrgendaSpacing.badgeInsets)
                .background(OrgendaTheme.tintedBackground(OrgendaTheme.previewMetadata), in: OrgendaCorners.standard)
                .accessibilityLabel("Priority \(priority)")
                .fixedSize()
        }
    }

    @ViewBuilder
    private func disclosureControl(title: String) -> some View {
        if canCollapse {
            Button(action: onToggleDisclosure) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    .animation(
                        OrgendaMotion.geometryAnimation(.selection, reduceMotion: reduceMotion),
                        value: isCollapsed
                    )
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, -22)
            .accessibilityLabel(isCollapsed ? "Expand \(title)" : "Collapse \(title)")
            .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
            .accessibilityIdentifier("org.preview.heading.disclosure.\(node.startByte)")
        } else {
            Color.clear
                .frame(width: 44, height: 44, alignment: .leading)
                .padding(.trailing, -22)
                .accessibilityHidden(true)
        }
    }

    private func todoControl(_ todoNode: ParsedOrgNode, title: String) -> some View {
        let keyword = (todoOverride ?? todoNode.text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let state = workflow.state(keyword)

        return Button { onCycleTODO(todoNode) } label: {
            Image(systemName: state?.symbol ?? "questionmark.circle")
                .foregroundStyle(state.map(OrgendaTheme.workflowColor) ?? .secondary)
                .font(.title3.weight(.medium))
                .contentTransition(.interpolate)
                .frame(minWidth: 28, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if !isTODOUpdating {
                Picker("Status", selection: Binding(
                    get: { keyword },
                    set: { selection in
                        guard selection != keyword,
                              let selectedState = workflow.state(selection) else { return }
                        onSetTODO(todoNode, selectedState)
                    }
                )) {
                    ForEach(workflow.states) { option in
                        Label(option.title, systemImage: option.symbol)
                            .tag(option.rawValue)
                    }
                }
                .pickerStyle(.inline)
            }
        }
        .menuOrder(.fixed)
        .disabled(isTODOUpdating)
        .accessibilityLabel("Change task state for \(title)")
        .accessibilityValue(isTODOUpdating ? String(localized: "\(state?.title ?? keyword), Updating") : (state?.title ?? keyword))
        .accessibilityHint(state.map {
            String(localized: "Tap to mark \(workflow.toggled($0).title). Touch and hold to choose a status.")
        } ?? String(localized: "Touch and hold to choose a status."))
        .accessibilityIdentifier("org.preview.todo.\(todoNode.startByte)")
    }

    private var headingFont: Font {
        switch level {
        case 1: .title3.bold()
        case 2: .callout.weight(.semibold)
        default: .subheadline.weight(.semibold)
        }
    }

    private var titleTextStyle: UIFont.TextStyle {
        switch level {
        case 1: .title3
        case 2: .callout
        default: .subheadline
        }
    }

    private struct HeadingPresentation {
        let titleFragments: [OrgPreviewInlineFragment]
        let plainTitle: String
        let titleContainsImage: Bool
        let tags: [String]
        let priority: String?

        init(node: ParsedOrgNode, todoOverride: String?, workflow: WorkspaceConfiguration.Workflow) {
            var fragments = node.child(ofType: "heading_title").map {
                OrgPreviewMarkup.fragments($0, trimSpaces: true)
            } ?? [.text(AttributedString(String(localized: "Untitled")))]

            var containsImage = false
            var plain = ""
            for fragment in fragments {
                switch fragment {
                case .text(let value):
                    plain.append(contentsOf: value.characters)
                case .image(let reference):
                    containsImage = true
                    plain.append(reference.label)
                case .math(let expression):
                    plain.append(expression.original)
                }
            }
            if plain.isEmpty { plain = String(localized: "Untitled") }

            if let keyword = todoOverride ?? node.todoNode?.text,
               let state = workflow.state(keyword.trimmingCharacters(in: .whitespacesAndNewlines)) {
                let color = OrgendaTheme.workflowColor(state)
                fragments = fragments.map { fragment in
                    guard case .text(var value) = fragment else { return fragment }
                    value.foregroundColor = color
                    return .text(value)
                }
            }

            self.titleFragments = fragments
            self.plainTitle = plain
            self.titleContainsImage = containsImage
            self.tags = node.parsedTags
            if let rawPriority = node.child(ofType: "priority")?.text
                .trimmingCharacters(in: .whitespacesAndNewlines), !rawPriority.isEmpty {
                self.priority = rawPriority.trimmingCharacters(in: OrgPreviewHeading.priorityTrimSet)
            } else {
                self.priority = nil
            }
        }
    }
}

private extension VerticalAlignment {
    enum PreviewHeadingFirstLineCenter: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions[VerticalAlignment.center]
        }
    }

    static let previewHeadingFirstLineCenter = VerticalAlignment(PreviewHeadingFirstLineCenter.self)
}

struct OrgPreviewListItem: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let node: ParsedOrgNode
    let checkboxOverride: String?
    let isCheckboxUpdating: Bool
    let onToggleCheckbox: (ParsedOrgNode) -> Void

    var body: some View {
        let fragments = contentFragments
        HStack(alignment: .firstTextBaseline, spacing: OrgendaSpacing.rowInset) {
            if let checkboxNode = node.checkboxNode {
                checkboxControl(checkboxNode, contentLabel: plainLabel(from: fragments))
            } else {
                Text(OrgPreviewMarkup.listMarker(node))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 28, minHeight: 24)
                    .accessibilityHidden(true)
            }

            OrgPreviewRichText(fragments: fragments, textStyle: .subheadline)
                .font(.subheadline)
                .foregroundStyle(isComplete ? .secondary : .primary)
                .strikethrough(isComplete, color: .secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: node.checkboxNode == nil ? 24 : 44, alignment: .leading)
        }
        .padding(.leading, listIndentation)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("org.preview.list-item.\(node.startByte)")
    }

    private func checkboxControl(_ checkboxNode: ParsedOrgNode, contentLabel: String) -> some View {
        Button { onToggleCheckbox(checkboxNode) } label: {
            let image = Image(systemName: isComplete ? "checkmark.square.fill" : "square")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isComplete ? OrgendaTheme.habit : .secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())

            if reduceMotion {
                image.contentTransition(.opacity)
            } else {
                image.contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(.plain)
        .disabled(isCheckboxUpdating)
        .accessibilityLabel(isComplete ? "Mark \(contentLabel) incomplete" : "Mark \(contentLabel) complete")
        .accessibilityValue(
            isCheckboxUpdating
                ? (isComplete ? "Checked, Updating" : "Unchecked, Updating")
                : (isComplete ? "Checked" : "Unchecked")
        )
        .accessibilityIdentifier("org.preview.checkbox.\(checkboxNode.startByte)")
    }

    private func plainLabel(from fragments: [OrgPreviewInlineFragment]) -> String {
        var result = ""
        if let tag = node.children.first(where: { $0.type == "description_tag" }) {
            result.append(contentsOf: OrgPreviewMarkup.attributed(tag).characters)
            result.append("  ")
        }
        for fragment in fragments {
            switch fragment {
            case .text(let value): result.append(contentsOf: value.characters)
            case .image(let reference): result.append(reference.label)
            case .math(let expression): result.append(expression.original)
            }
        }
        return result
    }

    private var contentFragments: [OrgPreviewInlineFragment] {
        guard let content = node.children.first(where: { $0.type == "list_item_content" }) else { return [] }
        return OrgPreviewMarkup.fragments(content, trimSpaces: true)
    }

    private var listIndentation: CGFloat {
        guard let markerNode = node.children.first(where: { $0.type.hasSuffix("list_marker") }) else {
            return 0
        }
        let spaces = markerNode.text.prefix { $0 == " " || $0 == "\t" }.count
        return CGFloat(min(spaces, 12)) * 4
    }

    private var isComplete: Bool {
        let source = checkboxOverride ?? node.checkboxNode?.text ?? ""
        return source.contains("[X]") || source.contains("[x]")
    }
}
