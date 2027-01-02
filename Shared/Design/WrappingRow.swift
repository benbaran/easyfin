import SwiftUI

/// A row that continues on the next line when it reaches the edge.
struct WrappingRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let arranged = arrange(subviews, within: proposal.width ?? .infinity)
        return CGSize(
            width: arranged.map(\.maxX).max() ?? 0,
            height: arranged.map(\.maxY).max() ?? 0
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, place) in zip(subviews, arrange(subviews, within: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY), proposal: ProposedViewSize(place.size)
            )
        }
    }

    private func arrange(_ subviews: Subviews, within width: CGFloat) -> [CGRect] {
        var places: [CGRect] = []
        var next = CGPoint.zero
        var bottom: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width {
                // A long name in very large text continues on its own next line.
                size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if next.x > 0, next.x + size.width > width {
                next = CGPoint(x: 0, y: bottom + spacing)
            }
            places.append(CGRect(origin: next, size: size))
            bottom = max(bottom, next.y + size.height)
            next.x += size.width + spacing
        }
        return places
    }
}
