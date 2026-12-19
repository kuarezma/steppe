import Foundation

/// Keeps the language chosen in the game's settings from crashing its next start.
///
/// The game stores the language and font list for its next start in `resource.lib`. With Turkish + `font1254.lib` or
/// Ukrainian + `font1251.lib` it crashes under Wine while loading the project (null write at 00427A2B), on every
/// start. The same language with `font1252.lib` starts, but has the wrong letters. The game loads the right font by
/// itself, later in the start, when the profile's language differs from `resource.lib`; it then corrects the profile.
/// So before each launch Steppe writes the safe font to `resource.lib` and English to the active profile.
public enum StartupLanguage {
    static let safeFont = #".\data\hud\font1252.lib"#
    static let englishTable = #".\data\locale\en\table.lng"#
    /// Languages the game pairs with a font list other than `font1252.lib` (its `data/locale/lang.loc`).
    static let localesWithOwnFont: Set<String> = ["cs", "pl", "ru", "uk", "tu"]

    /// Returns whether a file was changed. Does nothing for other languages or before the game has written `resource.lib`.
    @discardableResult
    public static func prepare(documentsGameDir: URL) throws -> Bool {
        let resourceURL = documentsGameDir.appendingPathComponent("resource.lib")
        guard let resource = read(resourceURL),
              let table = value(of: "LocaleTableFileName", in: resource),
              let locale = locale(fromTable: table), localesWithOwnFont.contains(locale) else { return false }
        var changed = try write(setting("FontsCollectionFileName", to: safeFont, in: resource), over: resource, to: resourceURL)

        guard let name = value(of: "ProfileName", in: resource), !name.isEmpty, name != ".", name != "..",
              !name.contains(where: { "/\\:".contains($0) }) else { return changed }
        let profileURL = documentsGameDir.appendingPathComponent("profiles/\(name)/profile.dat")
        if let profile = read(profileURL) {
            changed = try write(setting("lang", to: englishTable, in: profile), over: profile, to: profileURL) || changed
        }
        return changed
    }

    static func locale(fromTable path: String) -> String? {
        let parts = path.lowercased().split(separator: "\\")
        return parts.count >= 2 && parts.last == "table.lng" ? String(parts[parts.count - 2]) : nil
    }

    static func value(of key: String, in text: String) -> String? {
        valueRange(of: key, in: text).map { String(text[$0]).trimmingCharacters(in: .whitespaces) }
    }

    static func setting(_ key: String, to value: String, in text: String) -> String? {
        valueRange(of: key, in: text).map { text.replacingCharacters(in: $0, with: value) }
    }

    private static func valueRange(of key: String, in text: String) -> Range<String.Index>? {
        guard let prefix = text.range(of: "(?m)^[ \\t]*\(key)[ \\t]*=[ \\t]*", options: .regularExpression) else { return nil }
        let end = text[prefix.upperBound...].firstIndex(where: \.isNewline) ?? text.endIndex
        return prefix.upperBound..<end
    }

    /// Latin-1 preserves every byte of the game's ANSI files.
    private static func read(_ url: URL) -> String? {
        (try? Data(contentsOf: url)).flatMap { String(data: $0, encoding: .isoLatin1) }
    }

    private static func write(_ updated: String?, over original: String, to url: URL) throws -> Bool {
        guard let updated, updated != original, let data = updated.data(using: .isoLatin1) else { return false }
        try data.write(to: url, options: .atomic)
        return true
    }
}
