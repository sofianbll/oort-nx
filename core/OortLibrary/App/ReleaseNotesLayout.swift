import Foundation

/// Release notes as the update dialog lays them out: one entry per line of the notes, so the dialog's scrolling
/// (by line index) keeps working, each read as a section heading, a list item or plain text.
public enum ReleaseNotesLayout {
    public enum Kind: Equatable, Sendable {
        case heading, item, text, blank
    }

    public struct Line: Equatable, Sendable {
        public let kind: Kind
        /// The words shown, without the Markdown marker ("### ", "- ").
        public let text: String
    }

    public struct Content: Equatable, Sendable {
        public let highlight: String?
        public let details: String
        public let englishFallback: Bool
    }

    private static let titles: [AppLanguage: String] = [
        .french: "En français", .english: "In English", .german: "Deutsch", .italian: "Italiano",
        .spanish: "Español", .portugueseBrazil: "Português (Brasil)", .chineseSimplified: "简体中文",
    ]

    /// Keep a single readable language. The first summary item is the highlight; details keep their own group headings.
    public static func content(_ notes: String, language: AppLanguage) -> Content {
        let visible = notes.replacingOccurrences(of: #"(?s)<!--.*?(?:-->|$)"#, with: "", options: .regularExpression)
        let rows = visible.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let headings = headingsOutsideCode(rows)
        let boundaries = headings.indices.filter { (1...2).contains(headings[$0]) }
        let sections = boundaries.enumerated().reduce(into: [String: [Range<Int>]]()) { result, boundary in
            let (offset, start) = boundary
            guard headings[start] == 2, rows[start].hasPrefix("## ") else { return }
            let title = line(rows[start]).text
            guard titles.values.contains(title) else { return }
            let end = offset + 1 < boundaries.count ? boundaries[offset + 1] : rows.count
            result[title, default: []].append((start + 1)..<end)
        }
        func section(_ language: AppLanguage) -> Range<Int>? {
            guard let title = titles[language], let candidates = sections[title], candidates.count == 1,
                  let range = candidates.first, readable(rows[range]) else { return nil }
            return range
        }
        if sections.isEmpty {
            return Content(highlight: nil, details: readable(rows) ? visible : "", englishFallback: false)
        }
        if let preferred = section(language) { return result(in: preferred, rows: rows, headings: headings, fallback: false) }
        if let english = section(.english) {
            return result(in: english, rows: rows, headings: headings, fallback: language != .automatic)
        }
        return Content(highlight: nil, details: "", englishFallback: false)
    }

    private static func result(in range: Range<Int>, rows: [String], headings: [Int], fallback: Bool) -> Content {
        guard let start = range.first(where: { headings[$0] == 3 && ["En bref", "In short"].contains(line(rows[$0]).text) })
        else { return Content(highlight: nil, details: cleaned(Array(rows[range])), englishFallback: fallback) }
        let end = ((start + 1)..<range.upperBound).first { (1...3).contains(headings[$0]) } ?? range.upperBound
        let summary = (start + 1)..<end
        guard let first = summary.first(where: { headings[$0] == 0 && line(rows[$0]).kind == .item })
        else { return Content(highlight: nil, details: cleaned(Array(rows[range])), englishFallback: fallback) }
        let full = Array(rows[range.lowerBound..<start]) + rows[end..<range.upperBound]
        let remainingSummary = summary.filter { $0 != first }.map { rows[$0] }
        return Content(highlight: line(rows[first]).text,
                       details: cleaned(readable(full) ? full : remainingSummary), englishFallback: fallback)
    }

    private static func readable(_ rows: some Sequence<String>) -> Bool {
        rows.contains { row in
            let value = line(row)
            return (value.kind == .item || value.kind == .text) && !value.text.isEmpty
        }
    }

    private static func cleaned(_ rows: [String]) -> String {
        guard readable(rows) else { return "" }
        return rows.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Heading levels, ignoring fenced Markdown examples and indented code.
    private static func headingsOutsideCode(_ rows: [String]) -> [Int] {
        var fence: Substring?
        return rows.map { row in
            let text = row.drop { $0 == " " }
            guard row.count - text.count <= 3, text.first != "\t" else { return -1 }
            if let marker = text.first, marker == "`" || marker == "~" {
                let run = text.prefix { $0 == marker }
                if run.count >= 3 {
                    if let open = fence {
                        if run.first == open.first, run.count >= open.count,
                           text.dropFirst(run.count).allSatisfy(\.isWhitespace) { fence = nil }
                    } else { fence = run }
                    return -1
                }
            }
            guard fence == nil else { return -1 }
            let marks = text.prefix { $0 == "#" }
            return text.dropFirst(marks.count).first?.isWhitespace == true ? marks.count : 0
        }
    }

    public static func lines(_ notes: String) -> [Line] {
        notes.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line(String($0)) }
    }

    static func line(_ raw: String) -> Line {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return Line(kind: .blank, text: "") }
        if trimmed.hasPrefix("#") {
            return Line(kind: .heading, text: String(trimmed.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces))
        }
        for marker in ["- ", "* ", "• "] where trimmed.hasPrefix(marker) {
            return Line(kind: .item, text: String(trimmed.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces))
        }
        return Line(kind: .text, text: trimmed)
    }
}
