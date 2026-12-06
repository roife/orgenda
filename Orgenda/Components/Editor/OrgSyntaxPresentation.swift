import SwiftUI
import UIKit

@MainActor
enum OrgSyntaxPresentation {
    /// Pre-synthesized font variants for one editor pass so bold/italic spans
    /// never allocate CoreText `UIFontDescriptor` objects per span.
    struct FontSet {
        let regular: UIFont
        let bold: UIFont
        let italic: UIFont
        let boldItalic: UIFont

        init(bodyFont: UIFont) {
            self.regular = bodyFont
            self.bold = Self.variant(of: bodyFont, adding: .traitBold)
            self.italic = Self.variant(of: bodyFont, adding: .traitItalic)
            self.boldItalic = Self.variant(of: bodyFont, adding: [.traitBold, .traitItalic])
        }

        func font(adding traits: UIFontDescriptor.SymbolicTraits, to current: UIFont) -> UIFont {
            let isBold = current === bold || current === boldItalic || current.fontDescriptor.symbolicTraits.contains(.traitBold)
            let isItalic = current === italic || current === boldItalic || current.fontDescriptor.symbolicTraits.contains(.traitItalic)
            let wantBold = isBold || traits.contains(.traitBold)
            let wantItalic = isItalic || traits.contains(.traitItalic)
            switch (wantBold, wantItalic) {
            case (true, true): return boldItalic
            case (true, false): return bold
            case (false, true): return italic
            case (false, false): return regular
            }
        }

        private static func variant(of font: UIFont, adding traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
            let combined = font.fontDescriptor.symbolicTraits.union(traits)
            guard let descriptor = font.fontDescriptor.withSymbolicTraits(combined) else { return font }
            return UIFont(descriptor: descriptor, size: 0)
        }
    }

    static func bodyFont(compatibleWith traits: UITraitCollection) -> UIFont {
        let bodyDescriptor = UIFontDescriptor.preferredFontDescriptor(
            withTextStyle: .callout,
            compatibleWith: traits
        )
        let monospacedDescriptor = bodyDescriptor.withDesign(.monospaced) ?? bodyDescriptor
        return UIFont(descriptor: monospacedDescriptor, size: 0)
    }

    static func clampedSelection(_ range: NSRange, to textLength: Int) -> NSRange {
        guard range.location != NSNotFound else {
            return NSRange(location: 0, length: 0)
        }

        let location = min(max(0, range.location), textLength)
        return NSRange(location: location, length: min(range.length, textLength - location))
    }

    static func apply(
        _ kind: OrgHighlightKind,
        to textStorage: NSTextStorage,
        source: NSString,
        range: NSRange,
        fonts: FontSet,
        colorSchemeContrast: ColorSchemeContrast,
        workflow: WorkspaceConfiguration.Workflow
    ) {
        switch kind {
        case .heading:
            textStorage.addAttribute(.foregroundColor, value: OrgendaTheme.Syntax.heading, range: range)
            addFontTraits(.traitBold, fonts: fonts, to: textStorage, range: range)

        case .todo:
            let token = source.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            textStorage.addAttribute(
                .foregroundColor,
                value: workflow.state(token).map { UIColor(OrgendaTheme.workflowColor($0)) }
                    ?? OrgendaTheme.secondaryInkColor,
                range: range
            )
            addFontTraits(.traitBold, fonts: fonts, to: textStorage, range: range)

        case .priority:
            textStorage.addAttribute(
                .foregroundColor,
                value: priorityColor(for: source.substring(with: range)),
                range: range
            )
            addFontTraits(.traitBold, fonts: fonts, to: textStorage, range: range)

        case .tag:
            textStorage.addAttributes(
                [
                    .foregroundColor: OrgendaTheme.Syntax.tag,
                    .backgroundColor: OrgendaTheme.Syntax.tagBackground(contrast: colorSchemeContrast),
                ],
                range: range
            )

        case .planning:
            textStorage.addAttribute(.foregroundColor, value: OrgendaTheme.secondaryInkColor, range: range)
            addFontTraits(.traitBold, fonts: fonts, to: textStorage, range: range)

        case .timestamp:
            textStorage.addAttribute(.foregroundColor, value: OrgendaTheme.Syntax.timestamp, range: range)

        case .property, .table:
            textStorage.addAttribute(.foregroundColor, value: OrgendaTheme.Syntax.property, range: range)

        case .drawer:
            textStorage.addAttribute(.backgroundColor, value: OrgendaTheme.Syntax.drawerBackground(contrast: colorSchemeContrast), range: range)

        case .drawerDelimiter:
            textStorage.addAttribute(.foregroundColor, value: OrgendaTheme.Syntax.property, range: range)
            addFontTraits(.traitBold, fonts: fonts, to: textStorage, range: range)

        case .clock, .listMarker:
            textStorage.addAttribute(.foregroundColor, value: OrgendaTheme.Syntax.timestamp, range: range)
            addFontTraits(.traitBold, fonts: fonts, to: textStorage, range: range)

        case .progress:
            textStorage.addAttributes([
                .foregroundColor: OrgendaTheme.Syntax.progress,
                .backgroundColor: OrgendaTheme.Syntax.progressBackground(contrast: colorSchemeContrast),
            ], range: range)
            addFontTraits(.traitBold, fonts: fonts, to: textStorage, range: range)

        case .target, .keyword:
            textStorage.addAttribute(.foregroundColor, value: OrgendaTheme.Syntax.keyword, range: range)
            addFontTraits(.traitBold, fonts: fonts, to: textStorage, range: range)

        case .math, .macro, .verbatim:
            textStorage.addAttributes([
                .foregroundColor: OrgendaTheme.Syntax.literal,
                .backgroundColor: OrgendaTheme.tertiaryFillColor,
            ], range: range)

        case .comment, .quoteBlock:
            textStorage.addAttribute(.foregroundColor, value: OrgendaTheme.secondaryInkColor, range: range)
            addFontTraits(.traitItalic, fonts: fonts, to: textStorage, range: range)

        case .link:
            textStorage.addAttributes(
                [
                    .foregroundColor: OrgendaTheme.Syntax.link,
                    .underlineColor: OrgendaTheme.Syntax.link,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                ],
                range: range
            )

        case .bold:
            addFontTraits(.traitBold, fonts: fonts, to: textStorage, range: range)

        case .italic:
            addFontTraits(.traitItalic, fonts: fonts, to: textStorage, range: range)

        case .underline:
            textStorage.addAttribute(
                .underlineStyle,
                value: NSUnderlineStyle.single.rawValue,
                range: range
            )

        case .strikethrough:
            textStorage.addAttribute(
                .strikethroughStyle,
                value: NSUnderlineStyle.single.rawValue,
                range: range
            )

        case .code:
            textStorage.addAttributes(
                [
                    .foregroundColor: OrgendaTheme.Syntax.code,
                    .backgroundColor: OrgendaTheme.tertiaryFillColor,
                ],
                range: range
            )

        case .sourceBlock:
            textStorage.addAttributes(
                [
                    .foregroundColor: OrgendaTheme.inkColor,
                    .backgroundColor: OrgendaTheme.secondaryFillColor,
                ],
                range: range
            )

        case .checkbox:
            textStorage.addAttribute(
                .foregroundColor,
                value: checkboxColor(for: source.substring(with: range)),
                range: range
            )
            addFontTraits(.traitBold, fonts: fonts, to: textStorage, range: range)

        case .footnote:
            textStorage.addAttributes(
                [
                    .foregroundColor: OrgendaTheme.Syntax.footnote,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                ],
                range: range
            )
        }
    }

    static func applyWorkflowHeadingColors(_ headingRanges: [NSRange], to storage: NSTextStorage,
                                           source: NSString,
                                           workflow: WorkspaceConfiguration.Workflow) {
        var cachedLineLocation = -1
        var cachedColor: UIColor?
        for range in headingRanges {
            let lineRange = source.lineRange(for: range)
            let color: UIColor?
            if lineRange.location == cachedLineLocation {
                color = cachedColor
            } else {
                let line = source.substring(with: lineRange)
                let tokens = line.split(maxSplits: 2, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
                if tokens.count > 1, tokens[0].allSatisfy({ $0 == "*" }),
                   let state = workflow.state(String(tokens[1])) {
                    color = UIColor(OrgendaTheme.workflowColor(state))
                } else {
                    color = nil
                }
                cachedLineLocation = lineRange.location
                cachedColor = color
            }
            if let color {
                storage.addAttribute(.foregroundColor, value: color, range: range)
            }
        }
    }

    private static func priorityColor(for token: String) -> UIColor {
        if token.contains("#A") { return UIColor(OrgendaTheme.priorityColor(.high)) }
        if token.contains("#B") { return UIColor(OrgendaTheme.priorityColor(.medium)) }
        if token.contains("#C") { return UIColor(OrgendaTheme.priorityColor(.low)) }
        return OrgendaTheme.secondaryInkColor
    }

    private static func checkboxColor(for token: String) -> UIColor {
        if token.localizedCaseInsensitiveContains("x") { return UIColor(OrgendaTheme.success) }
        if token.contains("-") { return UIColor(OrgendaTheme.warning) }
        return OrgendaTheme.secondaryInkColor
    }

    private static func addFontTraits(
        _ traits: UIFontDescriptor.SymbolicTraits,
        fonts: FontSet,
        to textStorage: NSTextStorage,
        range: NSRange
    ) {
        var updates: [(NSRange, UIFont)] = []
        textStorage.enumerateAttribute(.font, in: range) { value, subrange, _ in
            let current = (value as? UIFont) ?? fonts.regular
            let next = fonts.font(adding: traits, to: current)
            if next !== current {
                updates.append((subrange, next))
            }
        }
        for (subrange, font) in updates {
            textStorage.addAttribute(.font, value: font, range: subrange)
        }
    }
}
