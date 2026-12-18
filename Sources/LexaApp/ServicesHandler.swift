import AppKit
import SwiftUI

/// Bridges macOS Services ("Look Up in Lexa"), URL scheme (`lexa://lookup?word=...`),
/// and a floating Quick Lookup panel for trackpad Force Click / cross-app lookups.
@MainActor
public final class LexaServicesHandler: NSObject, NSApplicationDelegate {
    public weak var model: AppModel?
    private var quickLookupPanel: NSPanel?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
    }

    public func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleURL(url)
        }
    }

    public func handleURL(_ url: URL) {
        guard url.scheme?.lowercased() == "lexa" else { return }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let word = components.queryItems?.first(where: { $0.name == "word" })?.value
            ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !word.isEmpty else { return }
        showQuickLookup(for: word)
    }

    /// Registered via Info.plist NSServices -> "Look Up in Lexa".
    @objc public func lookUpInLexa(
        _ pboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard let rawText = pboard.string(forType: .string) else { return }
        let cleaned = rawText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespacesAndNewlines)
            .prefix(4)
            .joined(separator: " ")
        guard !cleaned.isEmpty else { return }
        showQuickLookup(for: cleaned)
    }

    public func showQuickLookup(for word: String) {
        guard let model else { return }
        model.prepareQuickLookup(for: word)

        if quickLookupPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 380, height: 320),
                styleMask: [.titled, .closable, .nonactivatingPanel, .hudWindow, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.isMovableByWindowBackground = true
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

            let rootView = QuickLookupView(
                onOpenInMainWindow: { [weak self] targetWord in
                    guard let self, let model = self.model else { return }
                    self.quickLookupPanel?.orderOut(nil)
                    model.openWord(targetWord)
                    NSApp.activate(ignoringOtherApps: true)
                    if let mainWindow = NSApp.windows.first(where: { !($0 is NSPanel) }) {
                        mainWindow.makeKeyAndOrderFront(nil)
                    }
                },
                onClose: { [weak self] in
                    self?.quickLookupPanel?.orderOut(nil)
                }
            )
            .environmentObject(model)

            panel.contentView = NSHostingView(rootView: rootView)
            quickLookupPanel = panel
        }

        if let panel = quickLookupPanel {
            let mouseLocation = NSEvent.mouseLocation
            let origin = NSPoint(x: mouseLocation.x + 12, y: mouseLocation.y - 340)
            panel.setFrameOrigin(origin)
            clampToVisibleScreen(panel)
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func clampToVisibleScreen(_ window: NSWindow) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else {
            return
        }
        let visible = screen.visibleFrame
        var frame = window.frame
        frame.origin.x = max(visible.minX + 12, min(frame.origin.x, visible.maxX - frame.width - 12))
        frame.origin.y = max(visible.minY + 12, min(frame.origin.y, visible.maxY - frame.height - 12))
        window.setFrame(frame, display: true)
    }
}
