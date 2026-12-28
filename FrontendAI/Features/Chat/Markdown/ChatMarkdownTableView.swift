import SwiftUI

struct ChatMarkdownTableView: View {
    let rows: [ChatMarkdownBlock]
    let columns: [PresentationIntent.TableColumn]

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(rows) { row in
                    GridRow {
                        ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                            // Foundation omits empty cells; preserve their column positions.
                            CellLayout {
                                ChatMarkdownInlineView(parts: cell(in: row, column: index)?.parts ?? [])
                                    .fontWeight(row.kind == .tableHeaderRow ? .semibold : .regular)
                                    .padding(8)
                            }
                            .frame(minWidth: 70, maxWidth: CellLayout.limit, maxHeight: .infinity, alignment: alignment(column))
                            .gridColumnAlignment(horizontalAlignment(column))
                            .background(.primary.opacity(row.kind == .tableHeaderRow ? 0.09 : 0.03))
                        }
                    }
                    // A formula, a wrapped label and an empty cell can all have
                    // different heights. Draw the rule once below the entire row.
                    Rectangle()
                        .fill(.primary.opacity(0.12))
                        .frame(height: 0.5)
                        .gridCellUnsizedAxes(.horizontal)
                        .accessibilityHidden(true)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Table")
    }

    // A horizontal ScrollView proposes an unspecified width. Measure wrapped
    // text at the same width limit used by the grid before it fixes row heights.
    private struct CellLayout: Layout {
        static let limit: CGFloat = 260

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = min(proposal.width ?? Self.limit, Self.limit)
            return subviews[0].sizeThatFits(.init(width: width, height: nil))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }

    private func cell(in row: ChatMarkdownBlock, column: Int) -> ChatMarkdownBlock? {
        row.children.first { $0.kind == .tableCell(columnIndex: column) }
    }

    private func alignment(_ column: PresentationIntent.TableColumn) -> Alignment {
        switch column.alignment {
        case .left: .leading
        case .center: .center
        case .right: .trailing
        @unknown default: .leading
        }
    }

    private func horizontalAlignment(_ column: PresentationIntent.TableColumn) -> HorizontalAlignment {
        switch column.alignment {
        case .left: .leading
        case .center: .center
        case .right: .trailing
        @unknown default: .leading
        }
    }
}
