import Foundation

public enum L10n {
    public static func isTurkish(_ lang: AppLanguage) -> Bool {
        switch lang {
        case .turkish: return true
        case .english: return false
        case .system:
            return Locale.preferredLanguages.first?.lowercased().hasPrefix("tr") == true
        }
    }

    public static func t(_ tr: String, _ en: String, lang: AppLanguage) -> String {
        isTurkish(lang) ? tr : en
    }
}
