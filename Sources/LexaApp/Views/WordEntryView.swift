import LexaCore
import SwiftUI

public struct WordEntryView: View {
    @EnvironmentObject private var model: AppModel
    public let result: LookupResult
    public let onForceLookup: (String) -> Void

    public init(result: LookupResult, onForceLookup: @escaping (String) -> Void) {
        self.result = result
        self.onForceLookup = onForceLookup
    }

    private var entry: WordEntry { result.entry }
    private var isFavorite: Bool { model.isFavorite(entry.word) }
    private var isChineseHidden: Bool { model.isCurrentChineseHidden }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let bannerText = matchBannerText {
                    matchBanner(bannerText)
                }

                headerSection

                Divider()

                meaningsSection

                if !entry.derivatives.isEmpty {
                    derivativesSection
                }

                if !entry.synonyms.isEmpty || !entry.antonyms.isEmpty {
                    relatedWordsSection
                }

                if !entry.phrases.isEmpty {
                    phrasesSection
                }

                if entry.source == .ecdict || entry.source == .kaikki {
                    corpusAttributionFooter
                }
            }
            .frame(maxWidth: 740, alignment: .leading)
            .padding(.horizontal, 36)
            .padding(.vertical, 28)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: - Banners

    private var matchBannerText: String? {
        switch result.matchKind {
        case .lemma where result.query.lowercased() != entry.word.lowercased():
            return "Showing base form \"\(entry.word)\" for \"\(result.query)\""
        case .fuzzy:
            return "Showing closest match \"\(entry.word)\" for \"\(result.query)\""
        case .phrase:
            return "Phrase found inside entry \"\(entry.word)\""
        default:
            return nil
        }
    }

    private func matchBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: result.matchKind == .fuzzy ? "sparkles" : "arrow.turn.down.right")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.accentColor)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor.opacity(0.08))
        )
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(entry.word)
                    .font(.system(size: 38, weight: .bold, design: .serif))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            model.toggleCurrentChineseVisibility()
                        }
                    } label: {
                        Label(
                            isChineseHidden ? "Show Chinese" : "Hide Chinese",
                            systemImage: isChineseHidden ? "eye" : "eye.slash"
                        )
                        .font(.system(size: 12.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .help("Toggle Chinese meaning for this entry (⌘H)")

                    Button {
                        model.toggleFavorite(entry.word)
                    } label: {
                        Label(
                            isFavorite ? "Saved" : "Favorite",
                            systemImage: isFavorite ? "star.fill" : "star"
                        )
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isFavorite ? Color.orange : Color.primary)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .help(isFavorite ? "Remove from Favorites (⌘D)" : "Add to Favorites (⌘D)")
                }
            }

            HStack(spacing: 12) {
                if !entry.phoneticUS.isEmpty {
                    Text("US \(entry.phoneticUS)")
                        .font(.system(size: 14.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                let wordAudioID = "word-\(entry.word.lowercased())"
                let isPlaying = model.player.activeUtteranceID == wordAudioID
                Button {
                    model.playWord(entry.word)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isPlaying ? "waveform" : "speaker.wave.2.fill")
                            .symbolEffect(.pulse, isActive: isPlaying)
                        Text("US Audio")
                    }
                    .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.accentColor.opacity(0.14))
                .foregroundStyle(Color.accentColor)
                .controlSize(.small)
                .help("Play US pronunciation (⌘P)")
            }
        }
    }

    // MARK: - Meanings & Examples

    private var meaningsSection: some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(entry.senseGroups) { group in
                VStack(alignment: .leading, spacing: 14) {
                    Text(group.partOfSpeech.uppercased())
                        .font(.system(size: 11.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill(Color.accentColor.opacity(0.1))
                        )

                    let hasPerSenseChinese = group.senses.contains { !$0.chineseMeaning.isEmpty }
                    if !hasPerSenseChinese, let posGloss = entry.chineseMeaning(forPartOfSpeech: group.partOfSpeech) {
                        let posKey = "pos-\(group.partOfSpeech)"
                        let hideGroupChinese = isChineseHidden && !model.revealedSenseIDs.contains(posKey)
                        chineseGlossView(
                            text: posGloss,
                            isHidden: hideGroupChinese,
                            onToggle: {
                                if model.revealedSenseIDs.contains(posKey) {
                                    model.revealedSenseIDs.remove(posKey)
                                } else {
                                    model.revealedSenseIDs.insert(posKey)
                                }
                            }
                        )
                    }

                    ForEach(Array(group.senses.enumerated()), id: \.element.id) { index, sense in
                        senseRow(index: index + 1, sense: sense)
                    }
                }
            }
        }
    }

    private func senseRow(index: Int, sense: Sense) -> some View {
        let shouldHideChinese = isChineseHidden && !model.revealedSenseIDs.contains(sense.id)
        let sentenceID = "sent-\(entry.id)-\(sense.id)"
        let isSentencePlaying = model.player.activeUtteranceID == sentenceID

        return HStack(alignment: .top, spacing: 12) {
            Text("\(index).")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.tertiary)
                .frame(width: 20, alignment: .trailing)

            VStack(alignment: .leading, spacing: 6) {
                Text(sense.englishDefinition)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(.primary)
                    .lineSpacing(3)
                    .textSelection(.enabled)

                if !sense.chineseMeaning.isEmpty {
                    chineseGlossView(
                        text: sense.chineseMeaning,
                        isHidden: shouldHideChinese,
                        onToggle: { model.toggleSenseReveal(sense) }
                    )
                }

                if !sense.exampleSentence.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        HighlightedSentenceView(
                            sentence: sense.exampleSentence,
                            targetWord: entry.word
                        )
                        Button {
                            model.playSentence(sense.exampleSentence, id: sentenceID)
                        } label: {
                            Image(systemName: isSentencePlaying ? "waveform" : "speaker.wave.1")
                                .font(.system(size: 11.5))
                                .foregroundStyle(isSentencePlaying ? Color.accentColor : Color.secondary)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                        .help("Read example sentence aloud")
                    }
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.secondary.opacity(0.28))
                            .frame(width: 2)
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private func chineseGlossView(text: String, isHidden: Bool, onToggle: @escaping () -> Void) -> some View {
        Button(action: onToggle) {
            if isHidden {
                HStack(spacing: 5) {
                    Image(systemName: "eye")
                        .font(.system(size: 11))
                    Text("Reveal Chinese meaning")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.secondary.opacity(0.1))
                )
            } else {
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.15), value: isHidden)
        .help(isHidden ? "Click to peek at Chinese meaning" : "Click to hide Chinese meaning")
    }

    // MARK: - Derivatives

    private var derivativesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("DERIVATIVES", systemImage: "point.3.connected.trianglepath.dotted")

            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(entry.derivatives) { derivative in
                    WordChip(
                        title: derivative.word,
                        subtitle: derivative.partOfSpeech,
                        tint: .accentColor,
                        isKnown: model.hasWord(derivative.word),
                        onClick: { model.openWord(derivative.word) },
                        onForceClick: { onForceLookup(derivative.word) }
                    )
                }
            }
        }
    }

    // MARK: - Synonyms & Antonyms

    private var relatedWordsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !entry.synonyms.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("SYNONYMS", systemImage: "equal.circle")
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(entry.synonyms, id: \.self) { synonym in
                            WordChip(
                                title: synonym,
                                subtitle: nil,
                                tint: .green,
                                isKnown: model.hasWord(synonym),
                                onClick: { model.openWord(synonym) },
                                onForceClick: { onForceLookup(synonym) }
                            )
                        }
                    }
                }
            }

            if !entry.antonyms.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("ANTONYMS", systemImage: "arrow.left.arrow.right")
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(entry.antonyms, id: \.self) { antonym in
                            WordChip(
                                title: antonym,
                                subtitle: nil,
                                tint: .orange,
                                isKnown: model.hasWord(antonym),
                                onClick: { model.openWord(antonym) },
                                onForceClick: { onForceLookup(antonym) }
                            )
                        }
                    }
                }
            }
        }
    }

    // MARK: - Phrases

    private var phrasesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("PHRASES & COLLOCATIONS", systemImage: "text.quote")

            VStack(alignment: .leading, spacing: 10) {
                ForEach(entry.phrases) { phrase in
                    let hidePhraseChinese = isChineseHidden && !model.revealedPhraseIDs.contains(phrase.id)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(phrase.text)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)

                        Text(phrase.englishMeaning)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.primary.opacity(0.88))
                            .textSelection(.enabled)

                        if !phrase.chineseMeaning.isEmpty {
                            chineseGlossView(
                                text: phrase.chineseMeaning,
                                isHidden: hidePhraseChinese,
                                onToggle: { model.togglePhraseReveal(phrase) }
                            )
                        }

                        if !phrase.exampleSentence.isEmpty {
                            HighlightedSentenceView(
                                sentence: phrase.exampleSentence,
                                targetWord: phrase.text
                            )
                            .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor))
                    )
                }
            }
        }
    }

    private var corpusAttributionFooter: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
            Text(entry.source == .kaikki
                 ? "Offline entry powered by Wiktionary (Kaikki, CC BY-SA) and ECDICT (MIT)."
                 : "Offline entry powered by ECDICT (MIT).")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    private func sectionTitle(_ title: String, systemImage: String) -> some View {
        Label {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .tracking(0.8)
        } icon: {
            Image(systemName: systemImage)
                .font(.system(size: 11))
        }
        .foregroundStyle(.secondary)
    }
}

private struct WordChip: View {
    let title: String
    let subtitle: String?
    let tint: Color
    let isKnown: Bool
    let onClick: () -> Void
    let onForceClick: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isKnown ? Color.primary : Color.secondary)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill(isHovered ? tint.opacity(0.16) : tint.opacity(isKnown ? 0.08 : 0.05))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(tint.opacity(isHovered ? 0.45 : 0.2), lineWidth: 1)
        )
        .overlay(
            ForceClickOverlay(onClick: onClick, onForceClick: onForceClick)
        )
        .onHover { isHovered = $0 }
        .help(isKnown ? "Click to open • Force Click to preview" : "Click to look up • Force Click to preview")
    }
}
