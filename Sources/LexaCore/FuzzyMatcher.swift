import Foundation

/// Computes Damerau-Levenshtein distance for typo-tolerant dictionary lookup.
public enum FuzzyMatcher {
    public static func damerauLevenshtein(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs.lowercased())
        let b = Array(rhs.lowercased())
        let m = a.count
        let n = b.count

        if m == 0 { return n }
        if n == 0 { return m }

        var matrix = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in 0...m { matrix[i][0] = i }
        for j in 0...n { matrix[0][j] = j }

        for i in 1...m {
            for j in 1...n {
                let cost = (a[i - 1] == b[j - 1]) ? 0 : 1
                var value = min(
                    matrix[i - 1][j] + 1,      // deletion
                    matrix[i][j - 1] + 1,      // insertion
                    matrix[i - 1][j - 1] + cost // substitution
                )
                if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] {
                    value = min(value, matrix[i - 2][j - 2] + 1) // transposition
                }
                matrix[i][j] = value
            }
        }
        return matrix[m][n]
    }

    /// Maximum allowed edit distance proportional to query length.
    public static func maxAllowedDistance(for query: String) -> Int {
        switch query.count {
        case 0...2: return 0
        case 3...4: return 1
        case 5...9: return 2
        default: return 3
        }
    }
}
