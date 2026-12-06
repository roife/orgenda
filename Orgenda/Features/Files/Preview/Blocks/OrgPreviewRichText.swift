import SwiftUI
import UIKit

struct OrgPreviewRichText: View {
    let fragments: [OrgPreviewInlineFragment]
    var textStyle: UIFont.TextStyle = .body

    var body: some View {
        if fragments.contains(where: { if case .image = $0 { return true }; return false }) {
            OrgPreviewImageFlow(fragments: fragments, textStyle: textStyle)
        } else {
            OrgPreviewInlineText(fragments: fragments, textStyle: textStyle)
        }
    }
}

struct OrgPreviewInlineText: View {
    @Environment(\.orgPreviewSearchQuery) private var searchQuery
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.displayScale) private var displayScale

    let fragments: [OrgPreviewInlineFragment]
    var textStyle: UIFont.TextStyle = .body

    var body: some View {
        let highlighted = OrgPreviewSearchHighlight.fragments(fragments, query: searchQuery)
        let coalesced = Self.coalesceText(highlighted)
        if coalesced.count == 1, case .text(let only) = coalesced[0] {
            Text(only)
        } else {
            coalesced.reduce(Text("")) { result, fragment in
                switch fragment {
                case .text(let value):
                    return Text("\(result)\(Text(value))")
                case .image(let reference):
                    return Text("\(result)\(Text(reference.label))")
                case .math(let expression):
                    guard let rendered = OrgMathRendering.render(
                        expression,
                        textStyle: textStyle,
                        dynamicTypeSize: dynamicTypeSize,
                        colorScheme: colorScheme,
                        displayScale: displayScale
                    ) else {
                        return Text("\(result)\(Text(expression.original))")
                    }
                    let image = Text(Image(uiImage: rendered.image)).baselineOffset(-rendered.descent)
                    return Text("\(result)\(image)")
                }
            }
        }
    }

    private static func coalesceText(_ fragments: [OrgPreviewInlineFragment]) -> [OrgPreviewInlineFragment] {
        guard fragments.count > 1 else { return fragments }
        var result: [OrgPreviewInlineFragment] = []
        result.reserveCapacity(fragments.count)
        for fragment in fragments {
            if case .text(let next) = fragment,
               case .text(var previous)? = result.last {
                previous.append(next)
                result[result.count - 1] = .text(previous)
            } else {
                result.append(fragment)
            }
        }
        return result
    }
}
