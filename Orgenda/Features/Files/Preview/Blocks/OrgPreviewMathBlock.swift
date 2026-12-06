import SwiftUI

struct OrgPreviewMathBlock: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.displayScale) private var displayScale

    let expression: OrgMathExpression

    var body: some View {
        ScrollView(.horizontal) {
            if let rendered = OrgMathRendering.render(
                expression,
                textStyle: .body,
                dynamicTypeSize: dynamicTypeSize,
                colorScheme: colorScheme,
                displayScale: displayScale
            ) {
                Image(uiImage: rendered.image)
                    .accessibilityLabel(expression.original)
            } else {
                Text(expression.original)
                    .font(.body.monospaced())
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .textSelection(.enabled)
    }
}
