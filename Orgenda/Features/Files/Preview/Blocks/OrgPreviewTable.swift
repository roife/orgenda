import SwiftUI

struct OrgPreviewTable: View {
    let node: ParsedOrgNode

    var body: some View {
        let hasHeader = node.children.dropFirst().first?.type == "table_separator"
        // Precompute cell arrays and max column count once in O(R × C) instead of O(R² × C).
        var parsedRows: [(id: String, isSeparator: Bool, cells: [ParsedOrgNode?])] = []
        parsedRows.reserveCapacity(node.children.count)
        var maxColumns = 1
        for child in node.children {
            if child.type == "table_separator" {
                parsedRows.append((child.id, true, []))
            } else {
                let rowCells = Self.cells(in: child)
                if rowCells.count > maxColumns { maxColumns = rowCells.count }
                parsedRows.append((child.id, false, rowCells))
            }
        }
        let columnCount = maxColumns

        return ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: OrgendaSpacing.pageMargin, verticalSpacing: 0) {
                ForEach(Array(parsedRows.enumerated()), id: \.element.id) { index, row in
                    if row.isSeparator {
                        Divider().gridCellColumns(columnCount).gridCellUnsizedAxes(.horizontal)
                    } else {
                        GridRow {
                            ForEach(0..<columnCount, id: \.self) { column in
                                let cell = column < row.cells.count ? row.cells[column] : nil
                                OrgPreviewRichText(
                                    fragments: cell.map {
                                        OrgPreviewMarkup.fragments($0, trimSpaces: true)
                                    } ?? [.text(AttributedString(" "))],
                                    textStyle: .subheadline
                                )
                                .font(.subheadline)
                                .fontWeight(index == 0 && hasHeader ? .semibold : .regular)
                                .padding(.vertical, OrgendaSpacing.rowInset)
                                .textSelection(.enabled)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(.horizontal, OrgendaSpacing.contentInset)
        }
        .background(OrgendaTheme.groupedSurface, in: OrgendaCorners.standard)
        .accessibilityIdentifier("org.preview.table.\(node.startByte)")
    }

    private static func cells(in row: ParsedOrgNode) -> [ParsedOrgNode?] {
        var result: [ParsedOrgNode?] = []
        var current: ParsedOrgNode?
        var hasPipe = false
        for child in row.children {
            if child.type == "table_pipe" {
                if hasPipe { result.append(current); current = nil }
                hasPipe = true
            } else if child.type == "table_cell" { current = child }
        }
        if let current { result.append(current) }
        return result
    }
}
