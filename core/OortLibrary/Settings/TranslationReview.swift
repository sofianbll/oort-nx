import Foundation

/// Whether a person who speaks a language has read its texts. `Resources/TranslationReview.json` is the one place that
/// says so, for the Mac app, the PC app and the checks; a language it does not name, or names wrongly, counts as `ai`.
public enum TranslationReview: String, Sendable {
    case reviewed, ai

    private static let shipped: [String: TranslationReview] = {
        guard let file = L10n.resources()?.url(forResource: "TranslationReview", withExtension: "json") else { return [:] }
        do { return states(in: try Data(contentsOf: file)) } catch { return [:] }
    }()

    static func states(in data: Data) -> [String: TranslationReview] {
        do { return try JSONDecoder().decode([String: String].self, from: data).compactMapValues(TranslationReview.init) } catch { return [:] }
    }

    public static func of(_ language: AppLanguage) -> TranslationReview { of(language, in: shipped) }
    static func of(_ language: AppLanguage, in states: [String: TranslationReview]) -> TranslationReview { states[language.rawValue] ?? .ai }

    /// Where the player reports a mistake in `language`, the one shown; nil once it is reviewed, and then nothing is said.
    /// The address holds the form, a title and the language, nothing about the player. The form is named because the
    /// repository takes no blank issue.
    public static func reportPage(for language: AppLanguage) -> URL? { reportPage(for: language, in: shipped) }
    static func reportPage(for language: AppLanguage, in states: [String: TranslationReview]) -> URL? {
        guard of(language, in: states) == .ai else { return nil }
        return URL(string: "\(AppIdentity.projectPage)/issues/new?template=translation.yml&title=Translation%20error%20-%20\(language.rawValue)")
    }
}
