import AppKit

@MainActor
public protocol ReopenableWindow: AnyObject {
    var canBecomeMain: Bool { get }
    var isMiniaturized: Bool { get }
    func deminiaturize(_ sender: Any?)
    func makeKeyAndOrderFront(_ sender: Any?)
}

extension NSWindow: ReopenableWindow {}

@MainActor
public enum AppLifecycleCoordinator {
    /// Single-window utility app: quit completely when the last window closes.
    public static let shouldTerminateAfterLastWindowClosed: Bool = true

    /// Handles macOS Dock/Spotlight/Finder reopen events (`aevt,rapp`).
    /// Returns `false` if an existing main window was restored directly, or `true`
    /// if the system/SwiftUI scene should proceed normally (e.g., opening a new window).
    @discardableResult
    public static func handleReopen(
        windows: [any ReopenableWindow],
        hasVisibleWindows: Bool,
        activate: () -> Void,
        openMainWindow: () -> Void
    ) -> Bool {
        activate()

        if hasVisibleWindows {
            return true
        }

        if let mainWindow = windows.first(where: { $0.canBecomeMain }) {
            if mainWindow.isMiniaturized {
                mainWindow.deminiaturize(nil)
            }
            mainWindow.makeKeyAndOrderFront(nil)
            return false
        }

        openMainWindow()
        return true
    }
}
