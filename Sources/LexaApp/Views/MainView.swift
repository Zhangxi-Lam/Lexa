import LexaCore
import SwiftUI

public struct MainView: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var isSearchFocused: Bool
    public let onForceLookup: (String) -> Void

    public init(onForceLookup: @escaping (String) -> Void) {
        self.onForceLookup = onForceLookup
    }

    public var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 320)
        } detail: {
            detail
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    model.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(!model.canGoBack)
                .help("Back (⌘[)")

                Button {
                    model.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(!model.canGoForward)
                .help("Forward (⌘])")
            }

            ToolbarItem(placement: .principal) {
                searchField
            }
        }
        .onChange(of: model.searchFocusToken) { _, _ in
            isSearchFocused = true
        }
        .onAppear {
            isSearchFocused = true
        }
    }

    // MARK: - Search Bar

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.system(size: 12.5))
            TextField("Look up an English word or phrase…", text: $model.searchQuery)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .onSubmit {
                    model.submitSearch()
                }
            if !model.searchQuery.isEmpty {
                Button {
                    model.searchQuery = ""
                    isSearchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                        .font(.system(size: 12.5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(width: 340)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.22), lineWidth: 1)
        )
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $model.selectedSection) {
            Section {
                Label("Word Search", systemImage: "magnifyingglass")
                    .tag(SidebarSection.search)

                HStack {
                    Label("Favorites", systemImage: "star")
                    Spacer()
                    if !model.favorites.isEmpty {
                        Text("\(model.favorites.count)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.14)))
                    }
                }
                .tag(SidebarSection.favorites)
            }

            if !model.history.isEmpty {
                Section("Recent Lookups") {
                    ForEach(model.history.prefix(15)) { item in
                        Button {
                            model.openWord(item.word, recordHistory: false)
                        } label: {
                            HStack {
                                Image(systemName: "clock")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                                Text(item.word)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        ZStack(alignment: .top) {
            switch model.selectedSection {
            case .favorites:
                FavoritesView { word in
                    model.openWord(word)
                }
            case .search:
                if model.nonEnglishNotice {
                    ContentUnavailableView(
                        "English-Only Lookup (v1)",
                        systemImage: "character.book.closed",
                        description: Text("Enter an English word, inflected form, or phrase to search Lexa.")
                    )
                } else if let noQuery = model.noResultsQuery {
                    ContentUnavailableView(
                        "No Entry Found",
                        systemImage: "text.magnifyingglass",
                        description: Text("Lexa couldn't find \"\(noQuery)\". Try checking the spelling or searching a base form.")
                    )
                } else if let result = model.currentResult {
                    WordEntryView(result: result, onForceLookup: onForceLookup)
                } else {
                    welcomeView
                }
            }

            if isSearchFocused && !model.suggestions.isEmpty {
                suggestionsOverlay
            }
        }
    }

    private var suggestionsOverlay: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(model.suggestions) { suggestion in
                Button {
                    model.openSuggestion(suggestion)
                    isSearchFocused = false
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: icon(for: suggestion.matchKind))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Text(suggestion.entry.word)
                            .font(.system(size: 13.5, weight: .semibold, design: .serif))
                            .foregroundStyle(.primary)
                        if suggestion.matchKind == .phrase {
                            Text("(\(suggestion.matchedForm))")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                        } else if suggestion.matchKind == .fuzzy {
                            Text("did you mean?")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.accentColor)
                        }
                        Spacer()
                        Text(model.hideChineseByDefault ? suggestion.entry.briefEnglishMeaning : suggestion.entry.briefChineseMeaning)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .frame(maxWidth: 220, alignment: .trailing)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if suggestion.id != model.suggestions.last?.id {
                    Divider().padding(.leading, 40)
                }
            }
        }
        .frame(maxWidth: 520)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.regularMaterial)
                .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.18), lineWidth: 1)
        )
        .padding(.top, 8)
        .padding(.horizontal, 24)
    }

    private var welcomeView: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text("Lexa")
                    .font(.system(size: 42, weight: .bold, design: .serif))
                Text("An English-first dictionary for macOS")
                    .font(.system(size: 14.5))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 10) {
                Text("TRY A WORD")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(.tertiary)

                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(model.featuredWords, id: \.self) { word in
                        Button(word) {
                            model.openWord(word)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                    }
                }
                .frame(maxWidth: 440)
            }

            Text("Shortcuts: ⌘F Search · ⌘P US Audio · ⌘H Hide/Show Chinese · ⌘D Favorite")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func icon(for kind: MatchKind) -> String {
        switch kind {
        case .exact: return "text.magnifyingglass"
        case .lemma: return "arrow.turn.down.right"
        case .phrase: return "text.quote"
        case .prefix: return "magnifyingglass"
        case .fuzzy: return "sparkles"
        }
    }
}
