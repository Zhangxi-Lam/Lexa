import Foundation
import LexaCore
import SwiftUI

public enum SidebarSection: Hashable {
    case search
    case favorites
}

@MainActor
public final class AppModel: ObservableObject {
    public let dictionary: DictionaryService
    public let store: UserStateStore
    public let player = PronunciationPlayer()

    @Published public var selectedSection: SidebarSection = .search
    @Published public var searchQuery: String = "" {
        didSet {
            updateSuggestions()
        }
    }
    @Published public private(set) var suggestions: [SearchSuggestion] = []
    @Published public private(set) var currentResult: LookupResult?
    @Published public private(set) var nonEnglishNotice: Bool = false
    @Published public private(set) var noResultsQuery: String?

    @Published public private(set) var favorites: [FavoriteItem] = []
    @Published public private(set) var history: [HistoryItem] = []
    @Published public var favoritesQuery: String = ""
    @Published public var favoritesSort: FavoriteSortOrder = .recentlyAdded

    @Published public var hideChineseByDefault: Bool {
        didSet {
            store.setHideChineseByDefault(hideChineseByDefault)
        }
    }
    @Published public var speechRate: Float {
        didSet {
            store.setSpeechRate(speechRate)
        }
    }

    /// Per-entry override (nil means follow global preference).
    @Published public var perEntryHideChineseOverride: Bool?
    /// Individually peeked senses when Chinese meaning is hidden.
    @Published public var revealedSenseIDs: Set<String> = []
    /// Individually peeked phrases when Chinese meaning is hidden.
    @Published public var revealedPhraseIDs: Set<String> = []

    /// Back/forward navigation stack inside the current window.
    @Published private var backStack: [LookupResult] = []
    @Published private var forwardStack: [LookupResult] = []

    /// Compact Force Click / Services quick lookup state.
    @Published public var quickLookupResult: LookupResult?
    @Published public var quickLookupQuery: String = ""
    @Published public var quickLookupHideChineseOverride: Bool?

    @Published public var searchFocusToken: Int = 0

    public init(
        dictionary: DictionaryService = .loadBundled(),
        store: UserStateStore = UserStateStore()
    ) {
        self.dictionary = dictionary
        self.store = store
        self.favorites = store.favorites
        self.history = store.history
        self.hideChineseByDefault = store.preferences.hideChineseByDefault
        self.speechRate = store.preferences.speechRate
    }

    public var isCurrentChineseHidden: Bool {
        perEntryHideChineseOverride ?? hideChineseByDefault
    }

    public var isQuickLookupChineseHidden: Bool {
        quickLookupHideChineseOverride ?? hideChineseByDefault
    }

    public var canGoBack: Bool { !backStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }

    public var displayedFavorites: [FavoriteItem] {
        store.filteredFavorites(query: favoritesQuery, sort: favoritesSort)
    }

    public var featuredWords: [String] {
        ["curious", "resilient", "articulate", "subtle", "serendipity", "ephemeral", "create", "pragmatic"]
            .filter { dictionary.hasBundledEntry(for: $0) }
    }

    public func focusSearch() {
        selectedSection = .search
        searchFocusToken += 1
    }

    private func updateSuggestions() {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            suggestions = []
            nonEnglishNotice = false
            return
        }
        if !DictionaryService.isEnglishQuery(trimmed) {
            suggestions = []
            nonEnglishNotice = true
            return
        }
        nonEnglishNotice = false
        suggestions = dictionary.suggestions(for: trimmed, limit: 8)
    }

    public func submitSearch(_ rawQuery: String? = nil, recordHistory: Bool = true) {
        let query = (rawQuery ?? searchQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }

        selectedSection = .search
        if !DictionaryService.isEnglishQuery(query) {
            nonEnglishNotice = true
            noResultsQuery = nil
            return
        }

        nonEnglishNotice = false
        guard let result = dictionary.lookup(query) else {
            noResultsQuery = query
            return
        }

        noResultsQuery = nil
        navigate(to: result, pushToBackStack: true)
        searchQuery = result.entry.word
        suggestions = []

        if recordHistory {
            store.recordHistory(result.entry.word)
            history = store.history
        }
    }

    public func openWord(_ word: String, recordHistory: Bool = true) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchQuery = trimmed
        submitSearch(trimmed, recordHistory: recordHistory)
    }

    public func openSuggestion(_ suggestion: SearchSuggestion) {
        let result = LookupResult(
            query: searchQuery.trimmingCharacters(in: .whitespacesAndNewlines),
            entry: suggestion.entry,
            matchKind: suggestion.matchKind
        )
        selectedSection = .search
        noResultsQuery = nil
        nonEnglishNotice = false
        navigate(to: result, pushToBackStack: true)
        searchQuery = suggestion.entry.word
        suggestions = []
        store.recordHistory(suggestion.entry.word)
        history = store.history
    }

    public func goBack() {
        guard let previous = backStack.popLast() else { return }
        if let current = currentResult {
            forwardStack.append(current)
        }
        applyEntry(previous)
    }

    public func goForward() {
        guard let next = forwardStack.popLast() else { return }
        if let current = currentResult {
            backStack.append(current)
        }
        applyEntry(next)
    }

    private func navigate(to result: LookupResult, pushToBackStack: Bool) {
        if pushToBackStack, let current = currentResult, current.entry.id != result.entry.id {
            backStack.append(current)
            forwardStack.removeAll()
        }
        applyEntry(result)
    }

    private func applyEntry(_ result: LookupResult) {
        currentResult = result
        perEntryHideChineseOverride = nil
        revealedSenseIDs.removeAll()
        revealedPhraseIDs.removeAll()
        player.stop()
    }

    public func toggleCurrentChineseVisibility() {
        perEntryHideChineseOverride = !isCurrentChineseHidden
        revealedSenseIDs.removeAll()
        revealedPhraseIDs.removeAll()
    }

    public func toggleQuickLookupChineseVisibility() {
        quickLookupHideChineseOverride = !isQuickLookupChineseHidden
    }

    public func toggleSenseReveal(_ sense: Sense) {
        if revealedSenseIDs.contains(sense.id) {
            revealedSenseIDs.remove(sense.id)
        } else {
            revealedSenseIDs.insert(sense.id)
        }
    }

    public func togglePhraseReveal(_ phrase: Phrase) {
        if revealedPhraseIDs.contains(phrase.id) {
            revealedPhraseIDs.remove(phrase.id)
        } else {
            revealedPhraseIDs.insert(phrase.id)
        }
    }

    public func isFavorite(_ word: String) -> Bool {
        store.isFavorite(word)
    }

    public func toggleFavorite(_ word: String) {
        store.toggleFavorite(word)
        favorites = store.favorites
    }

    public func removeFavorite(_ word: String) {
        store.removeFavorite(word)
        favorites = store.favorites
    }

    public func clearHistory() {
        store.clearHistory()
        history = store.history
    }

    public func playWord(_ word: String) {
        player.speak(word, id: "word-\(word.lowercased())", rate: speechRate)
    }

    public func playSentence(_ sentence: String, id: String) {
        player.speak(sentence, id: id, rate: speechRate)
    }

    public func previewEntry(for word: String) -> WordEntry? {
        dictionary.entry(for: word)
    }

    public func hasWord(_ word: String) -> Bool {
        dictionary.hasBundledEntry(for: word)
    }

    // MARK: - Quick Lookup (Force Click / Services / URL scheme)

    public func prepareQuickLookup(for rawWord: String) {
        let trimmed = rawWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        quickLookupQuery = trimmed
        quickLookupHideChineseOverride = nil
        quickLookupResult = dictionary.lookup(trimmed)
        if let entry = quickLookupResult?.entry {
            store.recordHistory(entry.word)
            history = store.history
        }
    }
}
