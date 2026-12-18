import Foundation

/// Persists flat Favorites list, recent search history, and user preferences as JSON.
public final class UserStateStore {
    public let fileURL: URL
    public let maxHistoryCount: Int

    public private(set) var favorites: [FavoriteItem]
    public private(set) var history: [HistoryItem]
    public private(set) var preferences: UserPreferences

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(fileURL: URL? = nil, maxHistoryCount: Int = 50) {
        self.maxHistoryCount = maxHistoryCount
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.fileURL = appSupport
                .appendingPathComponent("Lexa", isDirectory: true)
                .appendingPathComponent("user_state.json")
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder

        if let data = try? Data(contentsOf: self.fileURL),
           let snapshot = try? decoder.decode(UserStateSnapshot.self, from: data) {
            self.favorites = snapshot.favorites
            self.history = snapshot.history
            self.preferences = snapshot.preferences
        } else {
            self.favorites = []
            self.history = []
            self.preferences = UserPreferences()
        }
    }

    // MARK: - Favorites (flat list for v1)

    public func isFavorite(_ word: String) -> Bool {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return favorites.contains { $0.id == key }
    }

    @discardableResult
    public func toggleFavorite(_ word: String, now: Date = Date()) -> Bool {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return false }
        if let idx = favorites.firstIndex(where: { $0.id == key }) {
            favorites.remove(at: idx)
            persist()
            return false
        } else {
            favorites.insert(FavoriteItem(word: key, addedAt: now), at: 0)
            persist()
            return true
        }
    }

    public func removeFavorite(_ word: String) {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        favorites.removeAll { $0.id == key }
        persist()
    }

    public func filteredFavorites(query: String, sort: FavoriteSortOrder) -> [FavoriteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = trimmed.isEmpty
            ? favorites
            : favorites.filter { $0.word.contains(trimmed) }

        switch sort {
        case .recentlyAdded:
            return base.sorted { $0.addedAt > $1.addedAt }
        case .alphabetical:
            return base.sorted { $0.word.localizedCaseInsensitiveCompare($1.word) == .orderedAscending }
        }
    }

    // MARK: - History

    public func recordHistory(_ word: String, now: Date = Date()) {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return }
        history.removeAll { $0.id == key }
        history.insert(HistoryItem(word: key, lookedUpAt: now), at: 0)
        if history.count > maxHistoryCount {
            history = Array(history.prefix(maxHistoryCount))
        }
        persist()
    }

    public func clearHistory() {
        history.removeAll()
        persist()
    }

    // MARK: - Preferences

    public func setHideChineseByDefault(_ value: Bool) {
        preferences.hideChineseByDefault = value
        persist()
    }

    public func setSpeechRate(_ value: Float) {
        preferences.speechRate = min(max(value, 0.25), 0.75)
        persist()
    }

    // MARK: - Persistence

    private func persist() {
        let snapshot = UserStateSnapshot(
            favorites: favorites,
            history: history,
            preferences: preferences
        )
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
