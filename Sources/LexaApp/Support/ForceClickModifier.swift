import AppKit
import SwiftUI

/// Detects macOS trackpad Force Click (stage 2 pressure) while preserving normal click handling.
public struct ForceClickOverlay: NSViewRepresentable {
    public let onClick: () -> Void
    public let onForceClick: () -> Void

    public init(onClick: @escaping () -> Void, onForceClick: @escaping () -> Void) {
        self.onClick = onClick
        self.onForceClick = onForceClick
    }

    public func makeNSView(context: Context) -> ForceClickNSView {
        let view = ForceClickNSView()
        view.onClick = onClick
        view.onForceClick = onForceClick
        return view
    }

    public func updateNSView(_ nsView: ForceClickNSView, context: Context) {
        nsView.onClick = onClick
        nsView.onForceClick = onForceClick
    }
}

public final class ForceClickNSView: NSView {
    public var onClick: (() -> Void)?
    public var onForceClick: (() -> Void)?
    private var didTriggerForceClick = false

    public override func mouseDown(with event: NSEvent) {
        didTriggerForceClick = false
        super.mouseDown(with: event)
    }

    public override func pressureChange(with event: NSEvent) {
        if event.stage == 2 && !didTriggerForceClick {
            didTriggerForceClick = true
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            onForceClick?()
        }
    }

    public override func mouseUp(with event: NSEvent) {
        if !didTriggerForceClick && bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick?()
        }
        didTriggerForceClick = false
    }
}
