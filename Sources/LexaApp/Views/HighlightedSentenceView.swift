import SwiftUI

/// Highlights occurrences of the target word (and common inflections) inside an example sentence.
public struct HighlightedSentenceView: View {
    public let sentence: String
    public let targetWord: String

    public init(sentence: String, targetWord: String) {
        self.sentence = sentence
        self.targetWord = targetWord
    }

    public var body: some View {
        Text(attributedSentence)
            .font(.system(size: 13.5))
            .foregroundStyle(.secondary)
            .lineSpacing(3)
            .textSelection(.enabled)
    }

    private var attributedSentence: AttributedString {
        var attributed = AttributedString(sentence)
        let trimmed = targetWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return attributed }

        let escaped = NSRegularExpression.escapedPattern(for: trimmed)
        let pattern: String
        if trimmed.contains(" ") {
            pattern = "(?i)\\b\(escaped)\\b"
        } else {
            pattern = "(?i)\\b\(escaped)(?:s|es|ed|d|ing|er|est|ly|y|ies|ied)?\\b"
        }

        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return attributed
        }

        let nsString = sentence as NSString
        let matches = regex.matches(in: sentence, range: NSRange(location: 0, length: nsString.length))
        for match in matches.reversed() {
            guard let stringRange = Range(match.range, in: sentence),
                  let attrStart = AttributedString.Index(stringRange.lowerBound, within: attributed),
                  let attrEnd = AttributedString.Index(stringRange.upperBound, within: attributed) else {
                continue
            }
            attributed[attrStart..<attrEnd].foregroundColor = .primary
            attributed[attrStart..<attrEnd].font = .system(size: 13.5, weight: .semibold)
        }
        return attributed
    }
}
