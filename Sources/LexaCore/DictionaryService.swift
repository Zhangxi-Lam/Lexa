import Foundation

/// Fully offline English-only dictionary lookup service.
/// Uses a bundled SQLite database (`lexa.sqlite`) in production, and also supports
/// an in-memory entry list initializer for unit tests.
public final class DictionaryService: @unchecked Sendable {
    private enum Backend {
        case sqlite(SQLiteDictionaryStore)
        case memory(byWord: [String: WordEntry], sortedKeys: [String], phraseIndex: [String: WordEntry])
    }

    private let backend: Backend

    public var entryCount: Int {
        switch backend {
        case .sqlite(let store):
            return store.entryCount
        case .memory(let byWord, _, _):
            return byWord.count
        }
    }

    public init(sqliteStore: SQLiteDictionaryStore) {
        self.backend = .sqlite(sqliteStore)
    }

    public init(entries: [WordEntry]) {
        var map: [String: WordEntry] = [:]
        var phrases: [String: WordEntry] = [:]
        for entry in entries {
            map[entry.word.lowercased()] = entry
            for phrase in entry.phrases {
                let key = phrase.text.lowercased()
                if phrases[key] == nil {
                    phrases[key] = entry
                }
            }
        }
        self.backend = .memory(
            byWord: map,
            sortedKeys: map.keys.sorted(),
            phraseIndex: phrases
        )
    }

    public static func loadBundled() -> DictionaryService {
        if let sqliteURL = Bundle.module.url(forResource: "lexa", withExtension: "sqlite"),
           let store = SQLiteDictionaryStore(url: sqliteURL) {
            return DictionaryService(sqliteStore: store)
        }
        if let jsonURL = Bundle.module.url(forResource: "dictionary", withExtension: "json"),
           let data = try? Data(contentsOf: jsonURL),
           let entries = try? JSONDecoder().decode([WordEntry].self, from: data) {
            return DictionaryService(entries: entries)
        }
        return DictionaryService(entries: [])
    }

    /// Returns true if the query contains only ASCII/English characters (v1 is English-only).
    public static func isEnglishQuery(_ rawQuery: String) -> Bool {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return trimmed.unicodeScalars.allSatisfy { scalar in
            (CharacterSet.letters.contains(scalar) && scalar.isASCII)
                || scalar == " " || scalar == "-" || scalar == "'"
        }
    }

    public func metadata() -> [String: String] {
        switch backend {
        case .sqlite(let store):
            return store.metadata()
        case .memory(let byWord, _, _):
            return ["sources": "in-memory", "entry_count": String(byWord.count)]
        }
    }

    public func entry(for word: String) -> WordEntry? {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        switch backend {
        case .sqlite(let store):
            return store.entry(for: key)
        case .memory(let byWord, _, _):
            return byWord[key]
        }
    }

    public func hasBundledEntry(for word: String) -> Bool {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return false }
        switch backend {
        case .sqlite(let store):
            return store.hasEntry(for: key)
        case .memory(let byWord, _, _):
            return byWord[key] != nil
        }
    }

    /// Instant autocomplete suggestions: exact, lemma, prefix, phrase, and typo-tolerant fuzzy matches.
    public func suggestions(for rawQuery: String, limit: Int = 8) -> [SearchSuggestion] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty, Self.isEnglishQuery(query) else { return [] }

        var results: [SearchSuggestion] = []
        var seen: Set<String> = []

        func append(_ suggestion: SearchSuggestion) {
            guard !seen.contains(suggestion.entry.id), results.count < limit else { return }
            seen.insert(suggestion.entry.id)
            results.append(suggestion)
        }

        // 1. Exact match
        if let exact = entry(for: query) {
            append(SearchSuggestion(entry: exact, matchKind: .exact, matchedForm: exact.word))
        }

        // 2. Lemma table + rule-based inflection match
        for lemmaEntry in lemmaMatches(for: query) {
            append(SearchSuggestion(entry: lemmaEntry, matchKind: .lemma, matchedForm: lemmaEntry.word))
        }

        // 3. Prefix matches
        for prefixEntry in prefixMatches(for: query, limit: limit) {
            append(SearchSuggestion(entry: prefixEntry, matchKind: .prefix, matchedForm: prefixEntry.word))
            if results.count >= limit { return results }
        }

        // 4. Phrase substring matches
        for match in phraseMatches(containing: query, limit: limit) {
            append(SearchSuggestion(entry: match.entry, matchKind: .phrase, matchedForm: match.phrase))
            if results.count >= limit { return results }
        }

        // 5. Fuzzy typo tolerance
        let maxDist = FuzzyMatcher.maxAllowedDistance(for: query)
        if maxDist > 0 && results.count < limit {
            let candidates = fuzzyCandidates(for: query, maxDistance: maxDist)
            var scored: [(word: String, distance: Int)] = []
            for candidate in candidates where !seen.contains(candidate) {
                let dist = FuzzyMatcher.damerauLevenshtein(query, candidate)
                if dist > 0 && dist <= maxDist {
                    scored.append((candidate, dist))
                }
            }
            scored.sort {
                if $0.distance != $1.distance { return $0.distance < $1.distance }
                return $0.word < $1.word
            }
            for item in scored {
                if let resolved = entry(for: item.word) {
                    append(SearchSuggestion(entry: resolved, matchKind: .fuzzy, matchedForm: resolved.word))
                }
                if results.count >= limit { break }
            }
        }

        return results
    }

    /// Resolves a submitted English query to a primary entry plus alternatives.
    public func lookup(_ rawQuery: String) -> LookupResult? {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty, Self.isEnglishQuery(query) else { return nil }

        // 1. Exact hit
        if let exact = entry(for: query) {
            let alts = suggestions(for: query, limit: 6).filter { $0.entry.id != exact.id }
            return LookupResult(query: query, entry: exact, matchKind: .exact, alternatives: alts)
        }

        // 2. Lemma / inflection hit
        if let lemmaEntry = lemmaMatches(for: query).first {
            let alts = suggestions(for: query, limit: 6).filter { $0.entry.id != lemmaEntry.id }
            return LookupResult(query: query, entry: lemmaEntry, matchKind: .lemma, alternatives: alts)
        }

        // 3. Exact phrase hit
        if let phraseEntry = exactPhraseEntry(for: query) {
            return LookupResult(query: query, entry: phraseEntry, matchKind: .phrase)
        }

        // 4. Best prefix or fuzzy hit
        let matches = suggestions(for: query, limit: 6)
        guard let best = matches.first else { return nil }
        return LookupResult(
            query: query,
            entry: best.entry,
            matchKind: best.matchKind,
            alternatives: Array(matches.dropFirst())
        )
    }

    // MARK: - Backend-specific queries

    private func lemmaMatches(for query: String) -> [WordEntry] {
        var found: [WordEntry] = []
        var seen: Set<String> = []

        if case .sqlite(let store) = backend, let dbBase = store.lemmaBase(for: query), let entry = store.entry(for: dbBase) {
            seen.insert(entry.id)
            found.append(entry)
        }

        for candidate in LemmaNormalizer.candidates(for: query) {
            if !seen.contains(candidate), let entry = entry(for: candidate) {
                seen.insert(entry.id)
                found.append(entry)
            }
        }
        return found
    }

    private func exactPhraseEntry(for phrase: String) -> WordEntry? {
        switch backend {
        case .sqlite(let store):
            return store.exactPhraseEntry(for: phrase)
        case .memory(_, _, let phraseIndex):
            return phraseIndex[phrase]
        }
    }

    private func prefixMatches(for prefix: String, limit: Int) -> [WordEntry] {
        switch backend {
        case .sqlite(let store):
            return store.prefixWords(for: prefix, limit: limit)
        case .memory(let byWord, let sortedKeys, _):
            return sortedKeys
                .filter { $0.hasPrefix(prefix) }
                .prefix(limit)
                .compactMap { byWord[$0] }
        }
    }

    private func phraseMatches(containing substring: String, limit: Int) -> [(phrase: String, entry: WordEntry)] {
        switch backend {
        case .sqlite(let store):
            return store.phraseMatches(containing: substring, limit: limit)
        case .memory(_, _, let phraseIndex):
            var results: [(String, WordEntry)] = []
            for (phrase, entry) in phraseIndex where phrase.contains(substring) {
                results.append((phrase, entry))
                if results.count >= limit { break }
            }
            return results
        }
    }

    private func fuzzyCandidates(for query: String, maxDistance: Int) -> [String] {
        switch backend {
        case .sqlite(let store):
            return store.fuzzyCandidateWords(for: query, maxDistance: maxDistance)
        case .memory(_, let sortedKeys, _):
            return sortedKeys.filter { abs($0.count - query.count) <= maxDistance }
        }
    }
}
