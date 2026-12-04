import AppKit
import SwiftUI

/// Keeps the standard macOS window controls available when SwiftUI installs the split view.
struct WindowControlsRestorer: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = WindowControlsHostView(frame: .zero)
        DispatchQueue.main.async { restoreControls(in: view.window, host: view) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let host = view as? WindowControlsHostView else { return }
        DispatchQueue.main.async { restoreControls(in: host.window, host: host) }
    }

    private func restoreControls(in window: NSWindow?, host: WindowControlsHostView) {
        guard let window else { return }
        window.styleMask.formUnion([.titled, .closable, .miniaturizable, .resizable])
        window.styleMask.remove(.fullSizeContentView)
        window.titlebarAppearsTransparent = false
        window.titleVisibility = .visible

        window.collectionBehavior.remove(.fullScreenPrimary)
        window.collectionBehavior.remove(.fullScreenAuxiliary)
        window.collectionBehavior.remove(.fullScreenAllowsTiling)
        window.collectionBehavior.insert(.fullScreenNone)
        window.collectionBehavior.insert(.fullScreenDisallowsTiling)

        if window.styleMask.contains(.fullScreen) {
            guard !host.isExitingFullScreen else { return }
            host.isExitingFullScreen = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak window, weak host] in
                guard let window, window.styleMask.contains(.fullScreen) else {
                    host?.isExitingFullScreen = false
                    return
                }
                window.toggleFullScreen(nil)
            }
            return
        }

        host.isExitingFullScreen = false
        for buttonType in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(buttonType) else { continue }
            button.isHidden = false
            button.alphaValue = 1
            button.isEnabled = true
        }
    }
}

private final class WindowControlsHostView: NSView {
    var isExitingFullScreen = false
}
