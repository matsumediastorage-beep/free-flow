import Foundation

/// How typed or pasted text becomes words on the list.
enum WordList {

    /// Adds each comma-separated word that isn't there yet, in order. Only an
    /// exact match counts as there: "kenji" and "Kenji" are two words.
    static func adding(_ input: String, to words: [String]) -> [String] {
        var result = words
        for part in input.split(separator: ",") {
            let word = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !word.isEmpty, !result.contains(word) { result.append(word) }
        }
        return result
    }
}

/// What the Words screen says when the list is not being used. Only the AI
/// cleanup pass reads it; the speech model has no way to.
enum WordsNotice {

    /// Nil when the words are being applied.
    static func text(for cleanup: EffectiveCleanup) -> String? {
        switch cleanup {
        case .claude, .apple:
            return nil
        case .off:
            return "AI cleanup is off, so these words are not being applied to what you dictate."
        case .basic:
            return
                "AI cleanup can't run on this Mac right now, so these words are not being applied to what you dictate."
        }
    }
}
