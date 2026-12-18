import SwiftUI

@main
struct LexaApp: App {
    @NSApplicationDelegateAdaptor(LexaServicesHandler.self) private var servicesHandler
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            MainView(onForceLookup: { word in
                servicesHandler.model = model
                servicesHandler.showQuickLookup(for: word)
            })
            .environmentObject(model)
            .frame(minWidth: 760, minHeight: 500)
            .onAppear {
                servicesHandler.model = model
            }
            .onOpenURL { url in
                servicesHandler.model = model
                servicesHandler.handleURL(url)
            }
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 980, height: 680)
        .commands {
            CommandGroup(after: .textEditing) {
                Button("Search Dictionary") {
                    model.focusSearch()
                }
                .keyboardShortcut("f", modifiers: .command)
            }

            CommandMenu("Word") {
                Button("Play US Pronunciation") {
                    if let word = model.currentResult?.entry.word {
                        model.playWord(word)
                    }
                }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(model.currentResult == nil)

                Button(model.isCurrentChineseHidden ? "Show Chinese Meaning" : "Hide Chinese Meaning") {
                    model.toggleCurrentChineseVisibility()
                }
                .keyboardShortcut("h", modifiers: .command)
                .disabled(model.currentResult == nil)

                Button(
                    model.currentResult.map { model.isFavorite($0.entry.word) ? "Remove from Favorites" : "Add to Favorites" }
                        ?? "Add to Favorites"
                ) {
                    if let word = model.currentResult?.entry.word {
                        model.toggleFavorite(word)
                    }
                }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(model.currentResult == nil)

                Divider()

                Button("Back") {
                    model.goBack()
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!model.canGoBack)

                Button("Forward") {
                    model.goForward()
                }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!model.canGoForward)

                Divider()

                Button("Favorites") {
                    model.selectedSection = .favorites
                }
                .keyboardShortcut("2", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}
