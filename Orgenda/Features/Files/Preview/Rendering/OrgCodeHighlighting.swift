import SwiftUI
import Highlighter

@MainActor
enum OrgCodeHighlighting {
    private final class CachedValue: NSObject {
        let attributed: AttributedString
        init(_ attributed: AttributedString) { self.attributed = attributed }
    }

    private static let cache: NSCache<NSString, CachedValue> = {
        let cache = NSCache<NSString, CachedValue>()
        cache.countLimit = 128
        cache.totalCostLimit = 16 * 1_024 * 1_024
        return cache
    }()
    private static var highlighters: [String: Highlighter] = [:]
    private static let languageAliases = [
        "elisp": "lisp",
        "emacs-lisp": "lisp",
        "shell-script": "bash",
    ]

    static func attributed(
        _ source: String,
        language: String?,
        colorScheme: ColorScheme,
        dynamicTypeSize: DynamicTypeSize
    ) -> AttributedString {
        let fontSize = OrgPreviewFontMetrics.pointSize(for: .footnote, dynamicTypeSize: dynamicTypeSize)
        let theme = OrgendaTheme.Syntax.codeTheme(for: colorScheme)
        let normalizedLanguage = language?.lowercased()
        let highlightingLanguage = normalizedLanguage.map { languageAliases[$0] ?? $0 }
        let highlighterKey = "\(theme)\u{0}\(fontSize)"
        let sourceKey = source.utf8.count > 256
            ? "\(source.utf8.count):\(LocalStore.digest(Data(source.utf8)))"
            : source
        let key = "\(theme)\u{0}\(fontSize)\u{0}\(highlightingLanguage ?? "")\u{0}\(sourceKey)" as NSString
        if let cached = cache.object(forKey: key) { return cached.attributed }

        if highlighters[highlighterKey] == nil, let created = Highlighter() {
            created.setTheme(theme, withFont: "Menlo-Regular", ofSize: fontSize)
            highlighters[highlighterKey] = created
        }

        guard let highlighted = highlighters[highlighterKey]?.highlight(source, as: highlightingLanguage) else {
            var value = AttributedString(source)
            value.font = .system(.footnote, design: .monospaced)
            return value
        }
        let mutable = NSMutableAttributedString(attributedString: highlighted)
        mutable.removeAttribute(.backgroundColor, range: NSRange(location: 0, length: mutable.length))
        let attributed = AttributedString(mutable)
        cache.setObject(CachedValue(attributed), forKey: key, cost: mutable.length * 16)
        return attributed
    }
}
