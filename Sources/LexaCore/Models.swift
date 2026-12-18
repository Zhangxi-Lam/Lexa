import Foundation

public struct Sense: Codable, Hashable, Identifiable, Sendable {
    public var id: String { "\(partOfSpeech)-\(englishDefinition.hashValue)" }
    public let partOfSpeech: String
    public let englishDefinition: String
    public let exampleSentence: String
    public let chineseMeaning: String

    public init(
        partOfSpeech: String,
        englishDefinition: String,
        exampleSentence: String,
        chineseMeaning: String
    ) {
        self.partOfSpeech = partOfSpeech
        self.englishDefinition = englishDefinition
        self.exampleSentence = exampleSentence
        self.chineseMeaning = chineseMeaning
    }
}

public struct SenseGroup: Hashable, Identifiable, Sendable {
    public var id: String { partOfSpeech }
    public let partOfSpeech: String
    public let senses: [Sense]
}

public struct Derivative: Codable, Hashable, Identifiable, Sendable {
    public var id: String { "\(word)-\(partOfSpeech)" }
    public let word: String
    public let partOfSpeech: String

    public init(word: String, partOfSpeech: String) {
        self.word = word
        self.partOfSpeech = partOfSpeech
    }
}

public struct Phrase: Codable, Hashable, Identifiable, Sendable {
    public var id: String { text }
    public let text: String
    public let englishMeaning: String
    public let exampleSentence: String
    public let chineseMeaning: String

    public init(
        text: String,
        englishMeaning: String,
        exampleSentence: String,
        chineseMeaning: String
    ) {
        self.text = text
        self.englishMeaning = englishMeaning
        self.exampleSentence = exampleSentence
        self.chineseMeaning = chineseMeaning
    }
}

public enum EntrySource: String, Codable, Hashable, Sendable {
    case bundled
    case ecdict
    case kaikki
}

public struct WordEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: String { word.lowercased() }
    public let word: String
    public let phoneticUS: String
    public let senses: [Sense]
    /// POS-level Chinese glosses used when entries come from corpora (e.g., ECDICT + Kaikki)
    /// without sense-by-sense Chinese alignment.
    public let posChinese: [String: String]
    public let derivatives: [Derivative]
    public let synonyms: [String]
    public let antonyms: [String]
    public let phrases: [Phrase]
    public let source: EntrySource

    public init(
        word: String,
        phoneticUS: String,
        senses: [Sense],
        posChinese: [String: String] = [:],
        derivatives: [Derivative] = [],
        synonyms: [String] = [],
        antonyms: [String] = [],
        phrases: [Phrase] = [],
        source: EntrySource = .bundled
    ) {
        self.word = word
        self.phoneticUS = phoneticUS
        self.senses = senses
        self.posChinese = posChinese
        self.derivatives = derivatives
        self.synonyms = synonyms
        self.antonyms = antonyms
        self.phrases = phrases
        self.source = source
    }

    enum CodingKeys: String, CodingKey {
        case word
        case phoneticUS
        case senses
        case posChinese
        case derivatives
        case synonyms
        case antonyms
        case phrases
        case source
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.word = try container.decode(String.self, forKey: .word)
        self.phoneticUS = try container.decode(String.self, forKey: .phoneticUS)
        self.senses = try container.decode([Sense].self, forKey: .senses)
        self.posChinese = try container.decodeIfPresent([String: String].self, forKey: .posChinese) ?? [:]
        self.derivatives = try container.decodeIfPresent([Derivative].self, forKey: .derivatives) ?? []
        self.synonyms = try container.decodeIfPresent([String].self, forKey: .synonyms) ?? []
        self.antonyms = try container.decodeIfPresent([String].self, forKey: .antonyms) ?? []
        self.phrases = try container.decodeIfPresent([Phrase].self, forKey: .phrases) ?? []
        self.source = try container.decodeIfPresent(EntrySource.self, forKey: .source) ?? .bundled
    }

    /// Groups senses while preserving their original part-of-speech order.
    public var senseGroups: [SenseGroup] {
        var order: [String] = []
        var grouped: [String: [Sense]] = [:]
        for sense in senses {
            if grouped[sense.partOfSpeech] == nil {
                order.append(sense.partOfSpeech)
                grouped[sense.partOfSpeech] = []
            }
            grouped[sense.partOfSpeech]?.append(sense)
        }
        return order.map { SenseGroup(partOfSpeech: $0, senses: grouped[$0] ?? []) }
    }

    public var briefEnglishMeaning: String {
        senses.first?.englishDefinition ?? ""
    }

    public var briefChineseMeaning: String {
        if let first = senses.first?.chineseMeaning, !first.isEmpty {
            return first
        }
        if let firstPos = senses.first?.partOfSpeech.lowercased(),
           let gloss = posChinese[firstPos], !gloss.isEmpty {
            return gloss
        }
        return posChinese.values.first ?? ""
    }

    public func chineseMeaning(forPartOfSpeech pos: String) -> String? {
        let key = pos.lowercased()
        if let exact = posChinese[key], !exact.isEmpty {
            return exact
        }
        if let general = posChinese["general"], !general.isEmpty {
            return general
        }
        return nil
    }
}

public enum MatchKind: String, Hashable, Sendable {
    case exact
    case lemma
    case phrase
    case prefix
    case fuzzy
}

public struct SearchSuggestion: Hashable, Identifiable, Sendable {
    public var id: String { "\(entry.id)-\(matchKind.rawValue)-\(matchedForm)" }
    public let entry: WordEntry
    public let matchKind: MatchKind
    public let matchedForm: String

    public init(entry: WordEntry, matchKind: MatchKind, matchedForm: String) {
        self.entry = entry
        self.matchKind = matchKind
        self.matchedForm = matchedForm
    }
}

public struct LookupResult: Hashable, Sendable {
    public let query: String
    public let entry: WordEntry
    public let matchKind: MatchKind
    public let alternatives: [SearchSuggestion]

    public init(
        query: String,
        entry: WordEntry,
        matchKind: MatchKind,
        alternatives: [SearchSuggestion] = []
    ) {
        self.query = query
        self.entry = entry
        self.matchKind = matchKind
        self.alternatives = alternatives
    }
}

public struct FavoriteItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String { word.lowercased() }
    public let word: String
    public let addedAt: Date

    public init(word: String, addedAt: Date = Date()) {
        self.word = word.lowercased()
        self.addedAt = addedAt
    }
}

public enum FavoriteSortOrder: String, CaseIterable, Identifiable, Sendable {
    case recentlyAdded = "Recently Added"
    case alphabetical = "Alphabetical"

    public var id: String { rawValue }
}

public struct HistoryItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String { word.lowercased() }
    public let word: String
    public let lookedUpAt: Date

    public init(word: String, lookedUpAt: Date = Date()) {
        self.word = word.lowercased()
        self.lookedUpAt = lookedUpAt
    }
}

public struct UserPreferences: Codable, Hashable, Sendable {
    public var hideChineseByDefault: Bool
    public var speechRate: Float

    public init(hideChineseByDefault: Bool = false, speechRate: Float = 0.48) {
        self.hideChineseByDefault = hideChineseByDefault
        self.speechRate = speechRate
    }
}

public struct UserStateSnapshot: Codable, Hashable, Sendable {
    public var favorites: [FavoriteItem]
    public var history: [HistoryItem]
    public var preferences: UserPreferences

    public init(
        favorites: [FavoriteItem] = [],
        history: [HistoryItem] = [],
        preferences: UserPreferences = UserPreferences()
    ) {
        self.favorites = favorites
        self.history = history
        self.preferences = preferences
    }
}
