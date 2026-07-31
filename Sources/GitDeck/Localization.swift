import Foundation

final class Localizer {
    static let supportedLanguages = ["zh-Hans", "en"]

    private(set) var languageCode: String

    init() {
        let preferred = Locale.preferredLanguages.first ?? "en"
        languageCode = preferred.lowercased().hasPrefix("zh") ? "zh-Hans" : "en"
    }

    func toggleLanguage() {
        languageCode = languageCode == "zh-Hans" ? "en" : "zh-Hans"
    }

    func text(_ key: String, arguments: [String: String] = [:]) -> String {
        let value = bundle(for: languageCode)?.localizedString(
            forKey: key,
            value: nil,
            table: "Localizable"
        ) ?? bundle(for: "en")?.localizedString(
            forKey: key,
            value: key,
            table: "Localizable"
        ) ?? key

        return arguments.reduce(value) { partial, entry in
            partial.replacingOccurrences(of: "{\(entry.key)}", with: entry.value)
        }
    }

    private func bundle(for language: String) -> Bundle? {
        guard let path = Bundle.main.path(forResource: language, ofType: "lproj") else {
            return nil
        }
        return Bundle(path: path)
    }
}
