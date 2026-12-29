import Foundation

enum FuzzyMatch {
    /// Higher is better; `nil` when some word of the query does not appear in order.
    static func score(_ query: String, in text: String) -> Int? {
        let target = Array(fold(text))
        var total = 0
        for term in fold(query).split(whereSeparator: \.isWhitespace) {
            guard let value = score(term: Array(term), in: target) else { return nil }
            total += value
        }
        return total
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
    }

    private static func score(term: [Character], in text: [Character]) -> Int? {
        var best: Int?
        for start in text.indices where text[start] == term[0] {
            var value = 0, position = start, previous = start - 1
            for character in term {
                guard let found = text[position...].firstIndex(of: character) else { value = .min; break }
                let boundary = found == 0 || !(text[found - 1].isLetter || text[found - 1].isNumber)
                value += 10 + (boundary ? 12 : 0) + (found == previous + 1 ? 15 : -min(found - previous, 12))
                previous = found
                position = found + 1
            }
            if value != .min { best = max(best ?? .min, value - min(start, 20)) }
        }
        return best
    }
}
