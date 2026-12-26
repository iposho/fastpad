import Foundation

/// Язык интерфейса: первый из языков системы, на который есть перевод, иначе английский.
/// Тексты лежат рядом с кодом: `tr("English", "Русский")`. Для проверок язык задаёт FASTPAD_LANG.
enum L10n {
    static let supported = ["en", "ru"]

    // Loaded once during session restoration, before presenting the UI.
    nonisolated(unsafe) static var preference = "system"
    static var code: String {
        forced ?? (supported.contains(preference) ? preference : systemCode)
    }

    private static let forced = ProcessInfo.processInfo.environment["FASTPAD_LANG"].flatMap {
        supported.contains($0) ? $0 : nil
    }
    private static let systemCode: String = {
        return Locale.preferredLanguages.lazy
            .map { String($0.prefix(2)) }
            .first { supported.contains($0) } ?? "en"
    }()

    /// Чтобы стандартные меню и диалоги macOS были на том же языке, что и остальной интерфейс.
    /// Действует со следующего запуска.
    static func applyToSystemUI(_ preference: String) {
        if supported.contains(preference) {
            UserDefaults.standard.set([preference], forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
    }

    static var isRussian: Bool { code == "ru" }

    static func tr(_ en: String, _ ru: String) -> String { isRussian ? ru : en }

    /// Русское склонение: 1 вкладка, 2 вкладки, 5 вкладок.
    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let mod100 = n % 100, mod10 = n % 10
        if mod100 >= 11 && mod100 <= 14 { return many }
        if mod10 == 1 { return one }
        if (2...4).contains(mod10) { return few }
        return many
    }
}
