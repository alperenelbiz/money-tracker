import Foundation

/// Matching that ignores case and Turkish letters, so "gunes firin" finds
/// "Güneş Fırın" and the two spellings count as one description.
nonisolated enum TextFold {
    static func fold(_ text: String) -> String {
        let mapped = text.map { character -> String in
            switch character {
            case "ç", "Ç": "c"
            case "ğ", "Ğ": "g"
            case "ı", "I", "İ", "i": "i"
            case "ö", "Ö": "o"
            case "ş", "Ş": "s"
            case "ü", "Ü": "u"
            default: String(character).lowercased()
            }
        }.joined()
        let plain = mapped.folding(options: [.diacriticInsensitive], locale: nil)
        return plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Words of the folded text, for "starts with" matching on any word.
    static func words(_ text: String) -> [String] {
        fold(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }
}
