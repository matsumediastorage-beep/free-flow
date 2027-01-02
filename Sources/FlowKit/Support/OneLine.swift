import Foundation

extension String {
    /// The text with its lines joined by single spaces and the empty ones left
    /// out, for the places that show a dictation on one line.
    var onOneLine: String {
        split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
