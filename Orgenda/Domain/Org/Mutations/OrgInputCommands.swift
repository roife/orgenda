import Foundation
import OrgTreeSitter

struct OrgTextEdit: Equatable {
    let range: NSRange
    let replacement: String
    let selection: NSRange
}

enum OrgInputCommand {
    case heading, checkbox, indent, outdent

    var title: String {
        switch self {
        case .heading: String(localized: "Insert heading")
        case .checkbox: String(localized: "Insert checkbox")
        case .indent: String(localized: "Indent")
        case .outdent: String(localized: "Outdent")
        }
    }
}

/// All editor ranges are UTF-16, including emoji and CJK selections.
enum OrgInputCommands {
    static func edit(_ command: OrgInputCommand, source: String, selection: NSRange) -> OrgTextEdit? {
        let text = source as NSString
        guard selection.location != NSNotFound, NSMaxRange(selection) <= text.length else { return nil }
        // A selection ending at the next line's start must not change that line.
        let selected = NSRange(location: selection.location, length: max(0, selection.length - 1))
        let range = text.lineRange(for: selected)
        let original = text.substring(with: range)
        var lines = original.components(separatedBy: "\n")
        let hasTrailingNewline = lines.last == "" && lines.count > 1
        if hasTrailingNewline { lines.removeLast() }
        var deltas: [(Int, Int)] = []
        var offset = range.location
        for index in lines.indices {
            let line = lines[index]
            let prefix: String
            var removed = 0
            let heading = headingExpression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))
            switch command {
            case .heading:
                prefix = heading == nil ? "* " : "*"
            case .checkbox:
                if let item = checkboxExpression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) {
                    guard item.range(at: 2).location == NSNotFound else {
                        offset += line.utf16.count + 1
                        continue
                    }
                    let insertAt = item.range(at: 1).length
                    lines[index] = (line as NSString).replacingCharacters(in: NSRange(location: insertAt, length: 0), with: "[ ] ")
                    deltas.append((offset + insertAt, 4))
                    offset += line.utf16.count + 1
                    continue
                }
                prefix = "- [ ] "
            case .indent:
                prefix = heading == nil ? "  " : "*"
            case .outdent:
                prefix = ""
                if let heading {
                    removed = heading.range(at: 1).length > 1 ? 1 : 0
                } else {
                    removed = line.hasPrefix("\t") ? 1 : min(2, line.prefix { $0 == " " }.count)
                }
            }
            lines[index] = prefix + String(line.dropFirst(removed))
            deltas.append((offset, prefix.utf16.count - removed))
            offset += line.utf16.count + 1
        }
        let replacement = lines.joined(separator: "\n") + (hasTrailingNewline ? "\n" : "")
        guard replacement != original else { return nil }
        func mapped(_ position: Int) -> Int {
            max(range.location, position + deltas.filter { $0.0 <= position }.reduce(0) { $0 + $1.1 })
        }
        let start = mapped(selection.location)
        let end = mapped(NSMaxRange(selection))
        return OrgTextEdit(range: range, replacement: replacement,
                           selection: NSRange(location: start, length: max(0, end - start)))
    }

    static func newline(source: String, selection: NSRange) -> OrgTextEdit? {
        let text = source as NSString
        guard selection.length == 0, selection.location <= text.length else { return nil }
        let lineRange = text.lineRange(for: selection)
        let rawLine = text.substring(with: lineRange)
        let line = rawLine.trimmingCharacters(in: .newlines)
        guard let item = listExpression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              selection.location >= lineRange.location + item.range.length else { return nil }
        // A list must belong to the document, never to a block or drawer. Parsing
        // through this line also protects incomplete containers while typing.
        let tree = OrgParser().parse(text.substring(to: NSMaxRange(lineRange)))
        let lineStartByte = source.utf8ByteOffset(forUTF16Offset: lineRange.location)
        guard !tree.hasIncompleteStructure,
              tree.rootNode.namedChildren.contains(where: {
                  $0.type == "list" && $0.namedChildren.contains { Int($0.startByte) == lineStartByte }
              }) else { return nil }
        let nsLine = line as NSString
        let body = nsLine.substring(from: item.range.length)
        if body.trimmingCharacters(in: .whitespaces).isEmpty {
            let range = NSRange(location: lineRange.location, length: line.utf16.count)
            return OrgTextEdit(range: range, replacement: "", selection: NSRange(location: range.location, length: 0))
        }
        let indentation = nsLine.substring(with: item.range(at: 1))
        var bullet = nsLine.substring(with: item.range(at: 2))
        if let number = Int(bullet.dropLast()), number < Int.max { bullet = "\(number + 1)\(bullet.suffix(1))" }
        let checkbox = item.range(at: 4).location == NSNotFound ? "" : "[ ] "
        let newline = rawLine.hasSuffix("\r\n") || (!rawLine.hasSuffix("\n") && source.contains("\r\n")) ? "\r\n" : "\n"
        let insertion = newline + indentation + bullet + " " + checkbox
        return OrgTextEdit(range: selection, replacement: insertion,
                           selection: NSRange(location: selection.location + insertion.utf16.count, length: 0))
    }

    /// Keep character boundaries without treating different Unicode spellings
    /// as identical source: native undo must restore the original code units.
    static func difference(from old: String, to new: String) -> OrgTextEdit {
        let oldUTF8 = old.utf8
        let newUTF8 = new.utf8

        // Fast-skip common UTF-8 prefix bytes, then snap back to a Character boundary.
        var oIdx = oldUTF8.startIndex
        var nIdx = newUTF8.startIndex
        while oIdx < oldUTF8.endIndex && nIdx < newUTF8.endIndex && oldUTF8[oIdx] == newUTF8[nIdx] {
            oldUTF8.formIndex(after: &oIdx)
            newUTF8.formIndex(after: &nIdx)
        }
        if oIdx == oldUTF8.endIndex && nIdx == newUTF8.endIndex {
            let end = old.utf16.count
            return OrgTextEdit(range: NSRange(location: end, length: 0), replacement: "",
                               selection: NSRange(location: end, length: 0))
        }

        // Round down to valid Character starts in both strings so grapheme clusters
        // are never split mid-character (and differing Unicode spellings diverge at the cluster start).
        var oldStart = Self.roundDown(oIdx, in: old)
        var newStart = Self.roundDown(nIdx, in: new)
        let oldPrefixBytes = oldUTF8.distance(from: oldUTF8.startIndex, to: oldStart)
        let newPrefixBytes = newUTF8.distance(from: newUTF8.startIndex, to: newStart)
        if oldPrefixBytes != newPrefixBytes {
            let minBytes = min(oldPrefixBytes, newPrefixBytes)
            oldStart = Self.roundDown(oldUTF8.index(oldUTF8.startIndex, offsetBy: minBytes), in: old)
            newStart = Self.roundDown(newUTF8.index(newUTF8.startIndex, offsetBy: minBytes), in: new)
        }
        // Step back if a multi-scalar character started earlier in either string.
        while oldStart > old.startIndex && newStart > new.startIndex {
            let prevO = old.index(before: oldStart)
            let prevN = new.index(before: newStart)
            if old[prevO].unicodeScalars.elementsEqual(new[prevN].unicodeScalars) { break }
            oldStart = prevO
            newStart = prevN
        }

        // Fast-skip common UTF-8 suffix bytes without crossing oldStart/newStart.
        var oEnd = oldUTF8.endIndex
        var nEnd = newUTF8.endIndex
        while oEnd > oldStart && nEnd > newStart {
            let prevO = oldUTF8.index(before: oEnd)
            let prevN = newUTF8.index(before: nEnd)
            if oldUTF8[prevO] != newUTF8[prevN] { break }
            oEnd = prevO
            nEnd = prevN
        }
        var oldEnd = Self.roundUp(oEnd, in: old)
        var newEnd = Self.roundUp(nEnd, in: new)
        let oldSuffixBytes = oldUTF8.distance(from: oldEnd, to: oldUTF8.endIndex)
        let newSuffixBytes = newUTF8.distance(from: newEnd, to: newUTF8.endIndex)
        if oldSuffixBytes != newSuffixBytes {
            let minSuffix = min(oldSuffixBytes, newSuffixBytes)
            oldEnd = Self.roundUp(oldUTF8.index(oldUTF8.endIndex, offsetBy: -minSuffix), in: old)
            newEnd = Self.roundUp(newUTF8.index(newUTF8.endIndex, offsetBy: -minSuffix), in: new)
        }
        if oldEnd < oldStart { oldEnd = oldStart }
        if newEnd < newStart { newEnd = newStart }
        // Advance forward if the boundary still splits a non-identical trailing grapheme.
        while oldEnd < old.endIndex && newEnd < new.endIndex {
            if old[oldEnd].unicodeScalars.elementsEqual(new[newEnd].unicodeScalars) { break }
            oldEnd = old.index(after: oldEnd)
            newEnd = new.index(after: newEnd)
        }

        let location = old.utf16.distance(from: old.startIndex, to: oldStart)
        let removedLength = old.utf16.distance(from: oldStart, to: oldEnd)
        let inserted = String(new[newStart..<newEnd])
        let insertedLength = inserted.utf16.count
        return OrgTextEdit(
            range: NSRange(location: location, length: removedLength),
            replacement: inserted,
            selection: NSRange(location: location + insertedLength, length: 0)
        )
    }

    private static func roundDown(_ index: String.Index, in string: String) -> String.Index {
        var cursor = index
        while cursor > string.startIndex, String.Index(cursor, within: string) == nil {
            string.utf8.formIndex(before: &cursor)
        }
        return String.Index(cursor, within: string) ?? string.startIndex
    }

    private static func roundUp(_ index: String.Index, in string: String) -> String.Index {
        var cursor = index
        while cursor < string.endIndex, String.Index(cursor, within: string) == nil {
            string.utf8.formIndex(after: &cursor)
        }
        return String.Index(cursor, within: string) ?? string.endIndex
    }

    private static let headingExpression = try! NSRegularExpression(pattern: #"^(\*+)[ \t]+"#)
    private static let checkboxExpression = try! NSRegularExpression(
        pattern: #"^([ \t]*(?:[-+]|\d+[.)])[ \t]+)(\[[ Xx-]\][ \t]*)?"#
    )
    private static let listExpression = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-+]|\d+[.)])([ \t]+)(?:\[[ Xx-]\]([ \t]+))?"#
    )
}

extension String {
    /// Converts a clamped UTF-16 code unit offset into its UTF-8 byte offset without copying substrings.
    func utf8ByteOffset(forUTF16Offset utf16Offset: Int) -> Int {
        let clamped = min(max(0, utf16Offset), utf16.count)
        let index = utf16.index(utf16.startIndex, offsetBy: clamped)
        return utf8.distance(from: utf8.startIndex, to: index)
    }

    /// Converts a clamped UTF-8 byte offset (rounded down to a valid character boundary) into a UTF-16 offset.
    func utf16Offset(forUTF8ByteOffset byteOffset: Int) -> Int {
        let clamped = min(max(0, byteOffset), utf8.count)
        var index = utf8.index(utf8.startIndex, offsetBy: clamped)
        while String.Index(index, within: self) == nil, index > utf8.startIndex {
            utf8.formIndex(before: &index)
        }
        return utf16.distance(from: utf16.startIndex, to: index)
    }
}
