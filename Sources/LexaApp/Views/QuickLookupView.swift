import LexaCore
import SwiftUI

/// Compact floating popover rendered for macOS Services, `lexa://lookup`, and Force Click previews.
public struct QuickLookupView: View {
    @EnvironmentObject private var model: AppModel
    public let onOpenInMainWindow: (String) -> Void
    public let onClose: () -> Void

    public init(
        onOpenInMainWindow: @escaping (String) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.onOpenInMainWindow = onOpenInMainWindow
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let result = model.quickLookupResult {
                let entry = result.entry
                let isFavorite = model.isFavorite(entry.word)
                let hideChinese = model.isQuickLookupChineseHidden

                HStack(alignment: .firstTextBaseline) {
                    Text(entry.word)
                        .font(.system(size: 24, weight: .bold, design: .serif))
                    Spacer()
                    Button {
                        model.toggleFavorite(entry.word)
                    } label: {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .foregroundStyle(isFavorite ? Color.orange : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(isFavorite ? "Remove from Favorites" : "Save to Favorites")
                }

                HStack(spacing: 8) {
                    if !entry.phoneticUS.isEmpty {
                        Text("US \(entry.phoneticUS)")
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        model.playWord(entry.word)
                    } label: {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("Play US pronunciation")
                }

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(entry.senses.prefix(3))) { sense in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sense.partOfSpeech.uppercased())
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                                Text(sense.englishDefinition)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.primary)
                                let chinese = !sense.chineseMeaning.isEmpty
                                    ? sense.chineseMeaning
                                    : (entry.chineseMeaning(forPartOfSpeech: sense.partOfSpeech) ?? "")
                                if !chinese.isEmpty {
                                    if hideChinese {
                                        Text("Chinese hidden")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.tertiary)
                                    } else {
                                        Text(chinese)
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }

                Divider()

                HStack {
                    Button {
                        model.toggleQuickLookupChineseVisibility()
                    } label: {
                        Label(
                            hideChinese ? "Show 中文" : "Hide 中文",
                            systemImage: hideChinese ? "eye" : "eye.slash"
                        )
                        .font(.system(size: 12))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button("Open in Lexa") {
                        onOpenInMainWindow(entry.word)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            } else {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                    Text("No entry found for \"\(model.quickLookupQuery)\"")
                        .font(.system(size: 13.5, weight: .medium))
                    Text("Lexa v1 supports English-only lookup.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Button("Close", action: onClose)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .padding(18)
        .frame(width: 380, height: 320)
        .background(.ultraThinMaterial)
    }
}
