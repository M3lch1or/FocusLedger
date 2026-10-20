import SwiftUI

/// A horizontal wrapping layout that tightly packs its subviews from left to right.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var alignment: HorizontalAlignment = .leading
    var verticalAlignment: VerticalAlignment = .top

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > width && currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
        }
        return CGSize(width: width, height: currentY + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var rows: [[Int]] = [[]]
        var rowWidth: CGFloat = 0
        for index in sizes.indices {
            let nextWidth = rowWidth + (rows[rows.count - 1].isEmpty ? 0 : spacing) + sizes[index].width
            if nextWidth > bounds.width, !rows[rows.count - 1].isEmpty {
                rows.append([])
                rowWidth = 0
            }
            rowWidth += (rows[rows.count - 1].isEmpty ? 0 : spacing) + sizes[index].width
            rows[rows.count - 1].append(index)
        }
        var currentY = bounds.minY
        for row in rows where !row.isEmpty {
            let width = row.reduce(CGFloat.zero) { $0 + sizes[$1].width } + CGFloat(row.count - 1) * spacing
            var currentX = bounds.minX + (alignment == .center ? max(0, (bounds.width - width) / 2) : 0)
            let lineHeight = row.map { sizes[$0].height }.max() ?? 0
            for index in row {
                let size = sizes[index]
                let y = currentY + (verticalAlignment == .center ? (lineHeight - size.height) / 2 : 0)
                subviews[index].place(at: CGPoint(x: currentX, y: y), proposal: ProposedViewSize(size))
                currentX += size.width + spacing
            }
            currentY += lineHeight + spacing
        }
    }
}
