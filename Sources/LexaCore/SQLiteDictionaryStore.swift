import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Read-only offline dictionary repository backed by system SQLite3.
public final class SQLiteDictionaryStore: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSLock()
    public let url: URL

    public init?(url: URL) {
        self.url = url
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close(handle) }
            return nil
        }
        self.db = handle
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    public var entryCount: Int {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM entries", -1, &stmt, nil) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_ROW else {
            return 0
        }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    public func metadata() -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [:] }
        var result: [String: String] = [:]
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT key, value FROM meta", -1, &stmt, nil) == SQLITE_OK else {
            return [:]
        }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let k = columnString(stmt, 0), let v = columnString(stmt, 1) {
                result[k] = v
            }
        }
        return result
    }

    public func hasEntry(for rawWord: String) -> Bool {
        let word = rawWord.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return false }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM entries WHERE word = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else {
            return false
        }
        bindText(stmt, 1, word)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    public func entry(for rawWord: String) -> WordEntry? {
        let word = rawWord.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        lock.lock()
        defer { lock.unlock() }
        return fetchEntryLocked(word: word)
    }

    public func lemmaBase(for rawWord: String) -> String? {
        let word = rawWord.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return nil }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT base_word FROM lemmas WHERE inflected = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else {
            return nil
        }
        bindText(stmt, 1, word)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return columnString(stmt, 0)
    }

    public func exactPhraseEntry(for rawPhrase: String) -> WordEntry? {
        let phrase = rawPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return nil }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT word FROM phrase_index WHERE phrase_text = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else {
            return nil
        }
        bindText(stmt, 1, phrase)
        guard sqlite3_step(stmt) == SQLITE_ROW, let word = columnString(stmt, 0) else {
            return nil
        }
        return fetchEntryLocked(word: word)
    }

    public func prefixWords(for prefix: String, limit: Int) -> [WordEntry] {
        let lower = prefix.lowercased()
        guard !lower.isEmpty, limit > 0 else { return [] }
        let upper = lower + "\u{FFFF}"

        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }
        var words: [String] = []
        var stmt: OpaquePointer?
        let sql = """
            SELECT word FROM entries
            WHERE word >= ? AND word < ?
            ORDER BY COALESCE(freq_rank, 999999) ASC, word ASC
            LIMIT ?
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        bindText(stmt, 1, lower)
        bindText(stmt, 2, upper)
        sqlite3_bind_int64(stmt, 3, Int64(limit))
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let word = columnString(stmt, 0) {
                words.append(word)
            }
        }
        sqlite3_finalize(stmt)
        return words.compactMap { fetchEntryLocked(word: $0) }
    }

    public func phraseMatches(containing substring: String, limit: Int) -> [(phrase: String, entry: WordEntry)] {
        let query = substring.lowercased()
        guard !query.isEmpty, limit > 0 else { return [] }
        let pattern = "%\(query)%"

        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }
        var pairs: [(String, String)] = []
        var stmt: OpaquePointer?
        let sql = """
            SELECT phrase_text, word FROM phrase_index
            WHERE phrase_text LIKE ?
            LIMIT ?
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        bindText(stmt, 1, pattern)
        sqlite3_bind_int64(stmt, 2, Int64(limit))
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let phrase = columnString(stmt, 0), let word = columnString(stmt, 1) {
                pairs.append((phrase, word))
            }
        }
        sqlite3_finalize(stmt)
        return pairs.compactMap { pair in
            guard let entry = fetchEntryLocked(word: pair.1) else { return nil }
            return (pair.0, entry)
        }
    }

    public func fuzzyCandidateWords(for query: String, maxDistance: Int, scanLimit: Int = 4000) -> [String] {
        guard maxDistance > 0 else { return [] }
        let minLen = max(1, query.count - maxDistance)
        let maxLen = query.count + maxDistance

        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }
        var words: [String] = []
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = """
            SELECT word FROM entries
            WHERE word_len BETWEEN ? AND ?
            ORDER BY COALESCE(freq_rank, 999999) ASC
            LIMIT ?
            """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_int64(stmt, 1, Int64(minLen))
        sqlite3_bind_int64(stmt, 2, Int64(maxLen))
        sqlite3_bind_int64(stmt, 3, Int64(scanLimit))
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let word = columnString(stmt, 0) {
                words.append(word)
            }
        }
        return words
    }

    // MARK: - Internal helpers (lock must be held)

    private func fetchEntryLocked(word: String) -> WordEntry? {
        guard let db else { return nil }

        var phoneticUS = ""
        var source: EntrySource = .bundled
        var posChinese: [String: String] = [:]

        do {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = "SELECT phonetic_us, source, pos_chinese_json FROM entries WHERE word = ? LIMIT 1"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
            bindText(stmt, 1, word)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            phoneticUS = columnString(stmt, 0) ?? ""
            if let rawSource = columnString(stmt, 1), let parsed = EntrySource(rawValue: rawSource) {
                source = parsed
            }
            if let rawJSON = columnString(stmt, 2),
               let data = rawJSON.data(using: .utf8),
               let map = try? JSONDecoder().decode([String: String].self, from: data) {
                posChinese = map
            }
        }

        // Senses
        var senses: [Sense] = []
        do {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = """
                SELECT pos, english_definition, example_sentence, chinese_meaning
                FROM senses WHERE word = ? ORDER BY sense_order ASC
                """
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, word)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    senses.append(
                        Sense(
                            partOfSpeech: columnString(stmt, 0) ?? "definition",
                            englishDefinition: columnString(stmt, 1) ?? "",
                            exampleSentence: columnString(stmt, 2) ?? "",
                            chineseMeaning: columnString(stmt, 3) ?? ""
                        )
                    )
                }
            }
        }

        // Derivatives
        var derivatives: [Derivative] = []
        do {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = "SELECT derived_word, part_of_speech FROM derivatives WHERE word = ?"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, word)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let dWord = columnString(stmt, 0) {
                        derivatives.append(
                            Derivative(word: dWord, partOfSpeech: columnString(stmt, 1) ?? "")
                        )
                    }
                }
            }
        }

        // Synonyms & Antonyms
        var synonyms: [String] = []
        var antonyms: [String] = []
        do {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = "SELECT kind, target_word FROM relations WHERE word = ?"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, word)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    guard let kind = columnString(stmt, 0), let target = columnString(stmt, 1) else { continue }
                    if kind == "synonym" {
                        synonyms.append(target)
                    } else if kind == "antonym" {
                        antonyms.append(target)
                    }
                }
            }
        }

        // Phrases
        var phrases: [Phrase] = []
        do {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            let sql = """
                SELECT text, english_meaning, example_sentence, chinese_meaning
                FROM phrases WHERE word = ?
                """
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                bindText(stmt, 1, word)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    if let text = columnString(stmt, 0) {
                        phrases.append(
                            Phrase(
                                text: text,
                                englishMeaning: columnString(stmt, 1) ?? "",
                                exampleSentence: columnString(stmt, 2) ?? "",
                                chineseMeaning: columnString(stmt, 3) ?? ""
                            )
                        )
                    }
                }
            }
        }

        return WordEntry(
            word: word,
            phoneticUS: phoneticUS,
            senses: senses,
            posChinese: posChinese,
            derivatives: derivatives,
            synonyms: synonyms,
            antonyms: antonyms,
            phrases: phrases,
            source: source
        )
    }

    private func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) {
        sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
    }

    private func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard let cString = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cString)
    }
}
