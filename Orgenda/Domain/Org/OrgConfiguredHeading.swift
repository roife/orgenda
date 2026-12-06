import Foundation
import OrgTreeSitter

enum OrgConfiguredHeading {
    static func workflow(in source: String, base: WorkspaceConfiguration.Workflow) -> WorkspaceConfiguration.Workflow {
        guard source.contains("#+"), source.range(of: "todo:", options: .caseInsensitive) != nil else {
            return base
        }
        return workflow(in: OrgParser().parse(source), base: base)
    }

    static func workflow(in tree: OrgSyntaxTree, base: WorkspaceConfiguration.Workflow) -> WorkspaceConfiguration.Workflow {
        var sequences: [WorkspaceConfiguration.Sequence] = []
        var styles = base.keywords
        // Only document-level declarations apply. Stop at an unfinished container
        // because recovery nodes after it may still belong to literal content.
        for node in tree.rootNode.namedChildren.prefix(while: { !$0.hasError && $0.type != "orphan_drawer_delimiter" }) {
            guard node.type == "keyword",
                  let name = node.child(named: "name")?.text.uppercased(),
                  ["#+TODO:", "#+SEQ_TODO:", "#+TYP_TODO:"].contains(name),
                  let value = node.child(named: "value")?.text else { continue }
            let words = value.split(whereSeparator: \.isWhitespace).map(String.init)
            var process: [String] = []
            var terminal: [String] = []
            var done = false
            for word in words {
                if word == "|" { done = true; continue }
                let token = String(word.prefix { $0 != "(" })
                guard !token.isEmpty else { continue }
                var localStyle = styles[token] ?? .init()
                localStyle.key = ""
                localStyle.log = .init()
                if let opening = word.firstIndex(of: "("), word.hasSuffix(")") {
                    let markers = String(word[word.index(after: opening)..<word.index(before: word.endIndex)])
                    let parts = markers.components(separatedBy: "/")
                    localStyle.key = String(parts[0].prefix { $0 != "!" && $0 != "@" })
                    func rule(_ value: String) -> WorkspaceConfiguration.LogRule {
                        value.contains("@") ? .note : value.contains("!") ? .time : .none
                    }
                    localStyle.log.enter = rule(parts[0])
                    localStyle.log.leave = parts.count > 1 ? rule(parts[1]) : .none
                }
                styles[token] = localStyle
                if done { terminal.append(token) } else { process.append(token) }
            }
            if terminal.isEmpty, process.count > 1 { terminal.append(process.removeLast()) }
            guard let initial = process.first, let complete = terminal.first else { continue }
            sequences.append(.init(id: "file-\(sequences.count)", process: process, terminal: terminal,
                                   initial: initial, complete: complete, reopen: initial))
        }
        return sequences.isEmpty ? base : .init(sequences: sequences, keywords: styles)
    }

    /// Reconstruct just the heading metadata; retain inline descendants when
    /// they remain wholly inside the title, preserving Org markup and offsets.
    /// Headings are strictly top-level document blocks, so non-heading subtrees
    /// are returned directly without reallocation.
    static func normalize(_ node: ParsedOrgNode, workflow: WorkspaceConfiguration.Workflow) -> ParsedOrgNode {
        guard node.type == "heading" else { return node }
        let bytes = Array(node.text.utf8)
        let count = bytes.count
        var position = 0
        while position < count && bytes[position] == 42 { position += 1 }
        while position < count && (bytes[position] == 9 || bytes[position] == 32) { position += 1 }
        var children = node.children.filter { $0.type == "heading_marker" || $0.type == "tag_list" }
        func make(_ type: String, _ start: Int, _ end: Int, children: [ParsedOrgNode] = []) -> ParsedOrgNode {
            ParsedOrgNode(id: "\(node.id):\(type):\(start)", type: type,
                          text: String(decoding: bytes[start..<end], as: UTF8.self),
                          startByte: node.startByte + start, endByte: node.startByte + end, children: children)
        }
        let tokenStart = position
        while position < count {
            let b = bytes[position]
            if b == 9 || b == 32 || b == 10 || b == 13 { break }
            position += 1
        }
        let token = String(decoding: bytes[tokenStart..<position], as: UTF8.self)
        if workflow.state(token) != nil {
            while position < count && (bytes[position] == 9 || bytes[position] == 32) { position += 1 }
            children.append(make("todo_keyword", tokenStart, position))
        } else { position = tokenStart }
        if let priorityEnd = Self.matchPriorityEnd(in: bytes, from: position) {
            children.append(make("priority", position, priorityEnd))
            position = priorityEnd
        }
        var end = node.children.first(where: { $0.type == "tag_list" }).map { $0.startByte - node.startByte } ?? count
        while end > position && (bytes[end - 1] == 10 || bytes[end - 1] == 13) { end -= 1 }
        if end > position {
            let inline = node.children.first(where: { $0.type == "heading_title" })?.children.filter {
                $0.startByte >= node.startByte + position && $0.endByte <= node.startByte + end
            } ?? []
            children.append(make("heading_title", position, end, children: inline))
        }
        return ParsedOrgNode(id: node.id, type: node.type, text: node.text, startByte: node.startByte,
                             endByte: node.endByte, children: children.sorted { $0.startByte < $1.startByte })
    }

    /// Matches `^\[#(?:[A-Z]|[0-9]{1,2})\][ \t]*` directly on UTF-8 bytes.
    private static func matchPriorityEnd(in bytes: [UInt8], from start: Int) -> Int? {
        let count = bytes.count
        guard start + 3 < count, bytes[start] == 91, bytes[start + 1] == 35 else { return nil } // "[#"
        var cursor = start + 2
        let first = bytes[cursor]
        if first >= 65 && first <= 90 { // A-Z
            cursor += 1
        } else if first >= 48 && first <= 57 { // 0-9
            cursor += 1
            if cursor < count && bytes[cursor] >= 48 && bytes[cursor] <= 57 {
                cursor += 1
            }
        } else {
            return nil
        }
        guard cursor < count && bytes[cursor] == 93 else { return nil } // "]"
        cursor += 1
        while cursor < count && (bytes[cursor] == 9 || bytes[cursor] == 32) { cursor += 1 }
        return cursor
    }
}
