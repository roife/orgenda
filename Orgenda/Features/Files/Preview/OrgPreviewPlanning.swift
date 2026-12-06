import SwiftUI

struct OrgPreviewPlanning: View {
    let node: ParsedOrgNode
    let pendingReplacements: [String: PendingSourceReplacement]
    let onEdit: (ParsedOrgNode, OrgPlanningEntryDraft) -> Void

    var body: some View {
        let entries = node.children.filter { $0.type == "planning_entry" }
        let isUpdating = entries.contains { pendingReplacements[$0.id] != nil }
        VStack(alignment: .leading, spacing: OrgendaSpacing.compactInset) {
            ForEach(entries) { entry in
                let source = pendingReplacements[entry.id]?.replacement ?? entry.text

                if let draft = OrgPlanningEntryDraft(source: source) {
                    OrgPreviewPlanningEntryControl(
                        entry: entry,
                        draft: draft,
                        isUpdating: isUpdating,
                        onEdit: { onEdit(entry, draft) }
                    )
                } else {
                    Label(
                        source.trimmingCharacters(in: .whitespacesAndNewlines),
                        systemImage: "calendar.badge.clock"
                    )
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .modifier(OrgPreviewMetadataSurface(fill: OrgendaTheme.tintedBackground(OrgendaTheme.event)))
                    .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("org.preview.planning.\(node.startByte)")
    }
}

struct OrgPreviewPlanningEntryControl: View {
    @Environment(\.locale) private var locale
    @State private var showsRawTimestamp = false
    let entry: ParsedOrgNode
    let draft: OrgPlanningEntryDraft
    let isUpdating: Bool
    let onEdit: () -> Void

    var body: some View {
        let presentation = OrgPreviewDateText(draft: draft, locale: locale)
        let formattedDate = presentation.date
        let formattedDetails = presentation.details
        let accessibleValue = showsRawTimestamp
            ? draft.source
            : ([presentation.keyword, formattedDate].compactMap { $0 } + formattedDetails).joined(separator: ", ")

        Button(action: onEdit) {
            HStack(alignment: .center, spacing: OrgendaSpacing.rowInset) {
                VStack(alignment: .leading, spacing: OrgendaSpacing.textGap) {
                    if showsRawTimestamp {
                        Text(draft.source.trimmingCharacters(in: .whitespacesAndNewlines))
                            .font(.caption.monospaced())
                    } else {
                        dateLine(keyword: presentation.keyword, date: formattedDate, details: formattedDetails)
                            .font(.caption)
                    }
                }
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "calendar")
                    .font(.system(size: 17))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "pencil.circle.fill")
                            .font(.system(size: 11))
                            .background(.background, in: Circle())
                            .offset(x: 4, y: 3)
                    }
                    .foregroundStyle(tint)
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)
            }
            .modifier(OrgPreviewMetadataSurface(fill: OrgendaTheme.tintedBackground(tint)))
        }
        .buttonStyle(.plain)
        .disabled(isUpdating)
        .contextMenu {
            Button {
                showsRawTimestamp.toggle()
            } label: {
                Label(showsRawTimestamp
                    ? presentation.localized("Show readable date", "显示易读日期", "顯示易讀日期")
                    : presentation.localized("Show Org timestamp", "显示 Org 时间戳", "顯示 Org 時間戳"),
                      systemImage: showsRawTimestamp ? "calendar" : "chevron.left.forwardslash.chevron.right")
            }
        }
        .accessibilityLabel(draft.keyword.map { String(localized: "Edit \($0.title) planning") } ?? String(localized: "Edit timestamp"))
        .accessibilityValue(isUpdating ? String(localized: "\(accessibleValue), Updating") : accessibleValue)
        .accessibilityHint("Edit the date and repeat rule. Touch and hold to show the Org timestamp.")
        .accessibilityIdentifier("org.preview.\(draft.keyword == nil ? "timestamp" : "planning").entry.\(entry.startByte)")
    }

    private func dateLine(keyword: String?, date: String, details: [String]) -> Text {
        let prefix = keyword.map { "\($0): " } ?? ""
        let suffix = details.isEmpty ? "" : " · " + details.joined(separator: " · ")
        return Text("\(Text(prefix).foregroundStyle(OrgendaTheme.previewMetadata))\(Text(date).foregroundStyle(.primary))\(Text(suffix).foregroundStyle(OrgendaTheme.previewMetadata))")
    }

    private var tint: Color {
        switch draft.keyword {
        case .scheduled: OrgendaTheme.event
        case .deadline: OrgendaTheme.overdue
        case .closed: OrgendaTheme.habit
        case nil: OrgendaTheme.weekend
        }
    }
}
