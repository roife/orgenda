import CryptoKit
import Foundation
import OrgTreeSitter

/// Reconstructs journal cards from their saved source without depending on a
/// particular year or on the lifetime of the workspace store.
enum JournalFileIndex {
    /// Extract cards from the tree already parsed for this document.
    static func entries(in document: WorkspaceDocument, directory: String,
                        previous: [JournalEntry], update: OrgSyntaxUpdate) -> [JournalEntry] {
        guard document.path.hasPrefix(directory + "/")
            || (directory == "journal" && document.path.split(separator: "/").dropLast().contains(where: {
                $0.lowercased() == "journal"
            })) else { return [] }
        var entries: [JournalEntry] = []
        var occurrences: [String: Int] = [:]
        var reusable: [Int: JournalEntry] = [:]
        for entry in previous {
            let range = entry.source.startByte..<entry.source.endByte
            guard let relocated = update.relocating(range), !update.affects(relocated) else { continue }
            reusable[relocated.lowerBound] = entry
        }

        let bytes = Array(document.contents.utf8)
        let headings = update.tree.rootNode.namedChildren
            .filter { $0.type == "heading" }
            .map { node in
                Heading(
                    level: node.text.prefix(while: { $0 == "*" }).count,
                    title: String(node.text.drop(while: { $0 == "*" }))
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                    startByte: Int(node.startByte), endByte: Int(node.endByte),
                    startLine: Int(node.startPoint.row) + 1
                )
            }
        let filename = URL(fileURLWithPath: document.path).deletingPathExtension().lastPathComponent
        let filenameDay = Day(filename: filename)

        func append(day: Day, title: String, bodyStart: Int, sourceStart: Int, end: Int, line: Int) {
            let (date, displayTitle) = day.entry(title: title)
            let identity = "\(document.path)\u{0}\(day.key)\u{0}\(title)"
            let occurrence = occurrences[identity, default: 0]
            occurrences[identity] = occurrence + 1
            let id = stableID("\(identity)\u{0}\(occurrence)")
            let source = SourceLocation(file: document.path, startByte: sourceStart, endByte: end, startLine: line)
            let body: String
            if let cached = reusable[sourceStart],
               cached.source.endByte - cached.source.startByte == end - sourceStart {
                body = cached.body
            } else {
                body = String(decoding: bytes[bodyStart..<end], as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            entries.append(JournalEntry(
                id: id,
                date: date, title: displayTitle, body: body,
                source: source
            ))
        }

        var currentDay = filenameDay
        for (index, heading) in headings.enumerated() {
            if heading.level == 1 {
                currentDay = Day(heading: heading.title) ?? filenameDay
            }
            guard let day = currentDay, heading.level <= 2 else { continue }
            let following = headings.dropFirst(index + 1)
            let end = following.first(where: { $0.level <= heading.level })?.startByte ?? bytes.count

            if heading.level == 1 {
                // A day heading groups its level-two entries. Its source is
                // only a card when the day has body text and no such entries.
                guard !following.prefix(while: { $0.level > 1 }).contains(where: { $0.level == 2 }) else { continue }
                let bodyRange = heading.endByte..<end
                let hasNonWhitespace = bytes[bodyRange].contains { (byte: UInt8) -> Bool in
                    byte != 32 && byte != 9 && byte != 10 && byte != 13
                }
                guard hasNonWhitespace else { continue }
                // For non-ASCII whitespace, confirm trimmed content is non-empty.
                if bytes[bodyRange].contains(where: { $0 >= 0x80 }),
                   String(decoding: bytes[bodyRange], as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continue
                }
            }

            append(day: day, title: heading.title, bodyStart: heading.endByte,
                   sourceStart: heading.startByte, end: end, line: heading.startLine)
        }

        if headings.isEmpty, let day = filenameDay,
           !document.contents.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            append(day: day, title: document.title, bodyStart: 0,
                   sourceStart: 0, end: bytes.count, line: 1)
        }
        return entries
    }

    private struct Heading {
        let level: Int
        let title: String
        let startByte: Int
        let endByte: Int
        let startLine: Int
    }

    private struct Day {
        let date: Date
        let key: String

        init?(heading: String) {
            guard let match = heading.firstMatch(of: #/^\d{4}-\d{2}-\d{2}(?=\s|$)/#)
            else { return nil }
            self.init(key: String(match.output))
        }

        init?(filename: String) {
            if filename.wholeMatch(of: #/\d{8}/#) != nil {
                let digits = Array(filename)
                self.init(key: String(digits[0..<4]) + "-" + String(digits[4..<6]) + "-" + String(digits[6..<8]))
            } else {
                guard filename.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil
                else { return nil }
                self.init(key: filename)
            }
        }

        private init?(key: String) {
            let values = key.split(separator: "-").compactMap { Int($0) }
            guard values.count == 3 else { return nil }
            let calendar = Calendar.orgGregorian
            let components = DateComponents(year: values[0], month: values[1], day: values[2])
            guard let date = calendar.date(from: components),
                  calendar.dateComponents([.year, .month, .day], from: date) == components
            else { return nil }
            self.date = date
            self.key = key
        }

        func entry(title: String) -> (Date, String) {
            guard let match = title.firstMatch(of: #/^\d{2}:\d{2}(?=\s|$)/#)
            else { return (date, title) }
            let time = match.output.split(separator: ":").compactMap { Int($0) }
            guard time.count == 2, (0..<24).contains(time[0]), (0..<60).contains(time[1])
            else { return (date, title) }
            let calendar = Calendar.orgGregorian
            let timedDate = calendar.date(bySettingHour: time[0], minute: time[1], second: 0, of: date) ?? date
            let text = title[match.range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            return (timedDate, text.isEmpty ? String(localized: "Journal entry") : text)
        }
    }

    private static func stableID(_ identity: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(identity.utf8)).prefix(16))
        // A name-derived custom UUID; unlike Hasher this survives process restarts.
        bytes[6] = (bytes[6] & 0x0f) | 0x80
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }
}
