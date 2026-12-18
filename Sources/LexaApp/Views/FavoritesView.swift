import LexaCore
import SwiftUI

public struct FavoritesView: View {
    @EnvironmentObject private var model: AppModel
    public let onSelectWord: (String) -> Void

    public init(onSelectWord: @escaping (String) -> Void) {
        self.onSelectWord = onSelectWord
    }

    public var body: some View {
        let items = model.displayedFavorites

        VStack(spacing: 0) {
            header
            Divider()

            if model.favorites.isEmpty {
                ContentUnavailableView(
                    "No Favorites Yet",
                    systemImage: "star",
                    description: Text("Click the star button on any word entry (or press ⌘D) to save it here.")
                )
            } else if items.isEmpty {
                ContentUnavailableView.search(text: model.favoritesQuery)
            } else {
                List(items) { item in
                    favoriteRow(item)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Favorites")
                    .font(.system(size: 20, weight: .bold, design: .serif))
                Text("\(model.favorites.count) saved \(model.favorites.count == 1 ? "word" : "words")")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            TextField("Filter saved words…", text: $model.favoritesQuery)
                .textFieldStyle(.roundedBorder)
                .frame(width: 190)

            Picker("Sort", selection: $model.favoritesSort) {
                ForEach(FavoriteSortOrder.allCases) { order in
                    Text(order.rawValue).tag(order)
                }
            }
            .labelsHidden()
            .frame(width: 145)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private func favoriteRow(_ item: FavoriteItem) -> some View {
        let preview = model.previewEntry(for: item.word)
        let hideChinese = model.hideChineseByDefault

        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.word)
                        .font(.system(size: 15.5, weight: .semibold, design: .serif))
                        .foregroundStyle(.primary)
                    if let phonetic = preview?.phoneticUS, !phonetic.isEmpty {
                        Text("US \(phonetic)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }

                if let preview {
                    if !hideChinese && !preview.briefChineseMeaning.isEmpty {
                        Text("\(preview.briefChineseMeaning) — \(preview.briefEnglishMeaning)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(preview.briefEnglishMeaning)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            Button {
                model.playWord(item.word)
            } label: {
                Image(systemName: "speaker.wave.2")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Play US pronunciation")

            Button {
                model.removeFavorite(item.word)
            } label: {
                Image(systemName: "star.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.orange)
            }
            .buttonStyle(.borderless)
            .help("Remove from Favorites")
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            onSelectWord(item.word)
        }
    }
}
