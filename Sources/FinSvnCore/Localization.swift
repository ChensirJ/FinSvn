import Foundation

public enum AppLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case en

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return L10n.isChinese ? "跟随系统 (System)" : "Follow System (跟随系统)"
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

/// Lightweight, shared bilingual (English / Simplified Chinese) localization helper
/// used by both `FinSvn.app` and `FinSvnFinderSync.appex`.
public enum L10n {
    public static var currentLanguage: AppLanguage {
        SharedStore.loadSettings().language
    }

    public static var isChinese: Bool {
        switch currentLanguage {
        case .zhHans:
            return true
        case .en:
            return false
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.lowercased().hasPrefix("zh")
        }
    }

    /// Returns the localized string matching the active language.
    @inline(__always)
    public static func t(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }
}
