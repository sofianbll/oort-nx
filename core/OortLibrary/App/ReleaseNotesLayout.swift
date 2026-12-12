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

    /// What the update dialogs show of a release's notes: the short summary ("### En bref", "### In short") of the
    /// player's language, else all of that language's notes. French has its own section; every other language reads
    /// the English one. Notes without those sections stay whole.
    public static func excerpt(_ notes: String, language: AppLanguage) -> String {
        let all = notes.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let spoken = (language == .french ? section("En français", of: all) : nil) ?? section("In English", of: all) ?? all
        let summary = section("En bref", of: spoken) ?? section("In short", of: spoken) ?? []
        // The summary already spaces its headings and items; Markdown blank lines just take up the small frame.
        let visible = summary.contains { line($0).kind == .item }
            ? summary.filter { line($0).kind != .blank }
            : spoken
        return visible.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The lines under a heading, up to the next one of its level or above; nil without that heading.
    private static func section(_ title: String, of lines: [String]) -> [String]? {
        func level(_ line: String) -> Int { line.drop { $0 == " " }.prefix { $0 == "#" }.count }
        guard let start = lines.firstIndex(where: { level($0) > 0 && Self.line($0).text == title }) else { return nil }
        return Array(lines[(start + 1)...].prefix { level($0) == 0 || level($0) > level(lines[start]) })
    }

    public static func lines(_ notes: String) -> [Line] {
        notes.components(separatedBy: "\n").map(line)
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
