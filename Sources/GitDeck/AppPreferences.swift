import AppKit

final class AppPreferences {
    static let shared = AppPreferences()
    static let fontSizeKey = "GitDeck.Appearance.BodyFontSize"
    static let authorsKey = "GitDeck.Appearance.HighlightedAuthors"
    static let fontRange = 11...18
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var bodyFontSize: Int {
        let value = defaults.object(forKey: Self.fontSizeKey) as? Int ?? 13
        return min(Self.fontRange.upperBound, max(Self.fontRange.lowerBound, value))
    }

    var highlightedAuthors: [String] {
        Self.normalizedAuthors(defaults.stringArray(forKey: Self.authorsKey) ?? [])
    }

    static func normalizedAuthors(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.flatMap { $0.components(separatedBy: .newlines) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    @discardableResult
    func adjustFontSize(by delta: Int) -> Bool {
        let current = bodyFontSize
        let updated = min(Self.fontRange.upperBound, max(Self.fontRange.lowerBound, current + delta))
        guard current != updated else { return false }
        defaults.set(updated, forKey: Self.fontSizeKey)
        return true
    }

    func save(fontSize: Int, authors: [String]) {
        defaults.set(min(Self.fontRange.upperBound, max(Self.fontRange.lowerBound, fontSize)), forKey: Self.fontSizeKey)
        defaults.set(Self.normalizedAuthors(authors), forKey: Self.authorsKey)
    }
}

enum AppTypography {
    enum Role { case body, secondary, title }

    static var bodySize: CGFloat { CGFloat(AppPreferences.shared.bodyFontSize) }

    static func font(_ role: Role = .body, weight: NSFont.Weight = .regular, monospaced: Bool = false, baseSize: CGFloat? = nil) -> NSFont {
        let base = baseSize ?? bodySize
        let size: CGFloat
        switch role {
        case .body: size = base
        case .secondary: size = base - 1
        case .title: size = base + 3
        }
        return monospaced
            ? .monospacedSystemFont(ofSize: size, weight: weight)
            : .systemFont(ofSize: size, weight: weight)
    }

    static func scaled(_ value: CGFloat) -> CGFloat { ceil(value * bodySize / 13) }
}
