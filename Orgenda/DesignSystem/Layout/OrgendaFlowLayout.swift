import SwiftUI

struct OrgendaFlowLayout: Layout {
    var horizontalSpacing: CGFloat = OrgendaSpacing.rowInset
    var verticalSpacing: CGFloat = OrgendaSpacing.inlineGap

    struct Cache {
        var measuredWidth: CGFloat?
        var subviewCount: Int = 0
        var size: CGSize = .zero
        var frames: [CGRect] = []
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(subviewCount: subviews.count)
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.measuredWidth = nil
        cache.subviewCount = subviews.count
        cache.frames.removeAll(keepingCapacity: true)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let proposedWidth = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil }
        if cache.subviewCount == subviews.count, cache.measuredWidth == proposedWidth, !cache.frames.isEmpty {
            return cache.size
        }
        let computed = layout(width: proposedWidth, subviews: subviews)
        cache.measuredWidth = proposedWidth
        cache.subviewCount = subviews.count
        cache.size = computed.size
        cache.frames = computed.frames
        return computed.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let proposedWidth = bounds.width.isFinite ? max(0, bounds.width) : nil
        let frames: [CGRect]
        if cache.subviewCount == subviews.count, cache.measuredWidth == proposedWidth, cache.frames.count == subviews.count {
            frames = cache.frames
        } else {
            let computed = layout(width: proposedWidth, subviews: subviews)
            cache.measuredWidth = proposedWidth
            cache.subviewCount = subviews.count
            cache.size = computed.size
            cache.frames = computed.frames
            frames = computed.frames
        }
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func layout(width proposedWidth: CGFloat?, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        let limit = proposedWidth ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        var frames: [CGRect] = []
        frames.reserveCapacity(subviews.count)
        let childProposal = ProposedViewSize(width: proposedWidth, height: nil)
        for subview in subviews {
            let size = subview.sizeThatFits(childProposal)
            if x > 0, x + size.width > limit {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: usedWidth, height: y + rowHeight), frames)
    }
}
