import AppKit
import SwiftUI

/// Keeps the standard macOS window controls available when SwiftUI installs the split view.
private struct WindowControlsRestorer: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async { restoreControls(in: view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { restoreControls(in: view.window) }
    }

    private func restoreControls(in window: NSWindow?) {
        guard let window else { return }
        window.styleMask.insert(.titled)
        window.titleVisibility = .visible
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(type) else { continue }
            button.isHidden = false
            button.alphaValue = 1
        }
    }
}
