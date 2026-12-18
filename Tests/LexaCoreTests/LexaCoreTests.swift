import XCTest
@testable import LexaCore

final class LexaCoreTests: XCTestCase {
    // MARK: - LemmaNormalizer

    func testLemmaNormalizerHandlesInflections() {
        XCTAssertTrue(LemmaNormalizer.candidates(for: "running").contains("run"))
        XCTAssertTrue(LemmaNormalizer.candidates(for: "created").contains("create"))
        XCTAssertTrue(LemmaNormalizer.candidates(for: "abandoned").contains("abandon"))
        XCTAssertTrue(LemmaNormalizer.candidates(for: "analyses").contains("analysis"))
        XCTAssertTrue(LemmaNormalizer.candidates(for: "achievements").contains("achievement"))
        XCTAssertTrue(LemmaNormalizer.candidates(for: "curiously").contains("curious"))
    }

    func testLemmaNormalizerHandlesIrregulars() {
        XCTAssertTrue(LemmaNormalizer.candidates(for: "went").contains("go"))
        XCTAssertTrue(LemmaNormalizer.candidates(for: "children").contains("child"))
        XCTAssertTrue(LemmaNormalizer.candidates(for: "ran").contains("run"))
        XCTAssertTrue(LemmaNormalizer.candidates(for: "better").contains("good"))
    }

    // MARK: - FuzzyMatcher

    func testFuzzyMatcherDamerauLevenshtein() {
        XCTAssertEqual(FuzzyMatcher.damerauLevenshtein("receive", "receive"), 0)
        XCTAssertEqual(FuzzyMatcher.damerauLevenshtein("recieve", "receive"), 1)
        XCTAssertEqual(FuzzyMatcher.damerauLevenshtein("acheive", "achieve"), 1)
        XCTAssertEqual(FuzzyMatcher.damerauLevenshtein("definately", "definitely"), 1)
    }

    // MARK: - DictionaryService (SQLite)

    func testBundledDictionaryLoadsWithCompleteFields() {
        let service = DictionaryService.loadBundled()
        XCTAssertGreaterThanOrEqual(service.entryCount, 40)

        let create = service.entry(for: "create")
        XCTAssertNotNil(create)
        XCTAssertFalse(create?.phoneticUS.isEmpty ?? true)
        XCTAssertFalse(create?.senses.isEmpty ?? true)
        XCTAssertFalse(create?.derivatives.isEmpty ?? true)
        XCTAssertFalse(create?.synonyms.isEmpty ?? true)
        XCTAssertFalse(create?.antonyms.isEmpty ?? true)
        XCTAssertFalse(create?.phrases.isEmpty ?? true)
    }

    func testExactLemmaPhrasePrefixAndFuzzyLookup() {
        let service = DictionaryService.loadBundled()

        // Exact
        let exact = service.lookup("create")
        XCTAssertEqual(exact?.entry.word, "create")
        XCTAssertEqual(exact?.matchKind, .exact)

        // Lemma
        let lemma = service.lookup("running")
        XCTAssertEqual(lemma?.entry.word, "run")
        XCTAssertEqual(lemma?.matchKind, .lemma)

        // Phrase
        let phrase = service.lookup("in the long run")
        XCTAssertEqual(phrase?.entry.word, "run")
        XCTAssertEqual(phrase?.matchKind, .phrase)

        // Typo tolerance
        let fuzzy = service.lookup("recieve")
        XCTAssertEqual(fuzzy?.entry.word, "receive")
        XCTAssertEqual(fuzzy?.matchKind, .fuzzy)

        // Prefix suggestions
        let suggestions = service.suggestions(for: "crea")
        let words = suggestions.map(\.entry.word)
        XCTAssertTrue(words.contains("create"))
        XCTAssertTrue(words.contains("creation"))
        XCTAssertTrue(words.contains("creative"))
    }

    func testPosChineseFallback() {
        let entry = WordEntry(
            word: "sample",
            phoneticUS: "/ˈsæmpəl/",
            senses: [
                Sense(
                    partOfSpeech: "noun",
                    englishDefinition: "A small part representing the whole.",
                    exampleSentence: "Take a sample.",
                    chineseMeaning: ""
                )
            ],
            posChinese: ["noun": "样本；样品"],
            source: .ecdict
        )
        XCTAssertEqual(entry.chineseMeaning(forPartOfSpeech: "noun"), "样本；样品")
        XCTAssertEqual(entry.briefChineseMeaning, "样本；样品")
    }

    func testEnglishOnlyValidationRejectsChineseQueries() {
        let service = DictionaryService.loadBundled()
        XCTAssertFalse(DictionaryService.isEnglishQuery("你好"))
        XCTAssertNil(service.lookup("你好"))
        XCTAssertTrue(service.suggestions(for: "创造").isEmpty)
        XCTAssertTrue(DictionaryService.isEnglishQuery("in the long run"))
        XCTAssertTrue(DictionaryService.isEnglishQuery("short-lived"))
    }

    // MARK: - UserStateStore

    func testFavoritesHistoryAndPreferencesPersistAcrossReloads() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fileURL = tempDir.appendingPathComponent("user_state.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = UserStateStore(fileURL: fileURL, maxHistoryCount: 3)

        let t1 = Date(timeIntervalSince1970: 100)
        let t2 = Date(timeIntervalSince1970: 200)
        XCTAssertTrue(store.toggleFavorite("vivid", now: t1))
        XCTAssertTrue(store.toggleFavorite("abandon", now: t2))
        XCTAssertTrue(store.isFavorite("vivid"))
        XCTAssertTrue(store.isFavorite("abandon"))

        // Sorting & filtering flat list
        XCTAssertEqual(
            store.filteredFavorites(query: "", sort: .recentlyAdded).map(\.word),
            ["abandon", "vivid"]
        )
        XCTAssertEqual(
            store.filteredFavorites(query: "", sort: .alphabetical).map(\.word),
            ["abandon", "vivid"]
        )
        XCTAssertEqual(
            store.filteredFavorites(query: "viv", sort: .alphabetical).map(\.word),
            ["vivid"]
        )

        // History deduplication & cap
        store.recordHistory("create")
        store.recordHistory("run")
        store.recordHistory("learn")
        store.recordHistory("focus")
        store.recordHistory("run")
        XCTAssertEqual(store.history.map(\.word), ["run", "focus", "learn"])

        // Preferences
        store.setHideChineseByDefault(true)
        store.setSpeechRate(0.42)

        // Reload from disk
        let reloaded = UserStateStore(fileURL: fileURL, maxHistoryCount: 3)
        XCTAssertEqual(reloaded.favorites.count, 2)
        XCTAssertTrue(reloaded.preferences.hideChineseByDefault)
        XCTAssertEqual(reloaded.preferences.speechRate, 0.42, accuracy: 0.001)
        XCTAssertEqual(reloaded.history.map(\.word), ["run", "focus", "learn"])

        // Unfavorite
        XCTAssertFalse(reloaded.toggleFavorite("vivid"))
        XCTAssertFalse(reloaded.isFavorite("vivid"))
    }
}
