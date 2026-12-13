import Foundation

enum ResolvedLanguage: String, Sendable {
    case zh
    case en
}

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh"
    case en = "en"

    var id: String { rawValue }

    var resolved: ResolvedLanguage {
        switch self {
        case .zhHans:
            return .zh
        case .en:
            return .en
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("zh") ? .zh : .en
        }
    }

    func pickerTitle(_ current: ResolvedLanguage) -> String {
        switch self {
        case .system: return current == .zh ? "跟随系统" : "System"
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

struct L10n: Sendable {
    let lang: ResolvedLanguage

    var isZh: Bool { lang == .zh }

    func callAsFunction(_ zh: String, _ en: String) -> String {
        lang == .zh ? zh : en
    }
}
