import SwiftUI
import AppKit
import MacAppCleanerKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var onReopenWindow: (() -> Void)?

    override init() {
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let image = AppBrandIcon.image {
            NSApp.applicationIconImage = image
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        AppLifecycleCoordinator.shouldTerminateAfterLastWindowClosed
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppLifecycleCoordinator.handleReopen(
            windows: sender.windows,
            hasVisibleWindows: flag,
            activate: { sender.activate(ignoringOtherApps: true) },
            openMainWindow: { [weak self] in
                self?.onReopenWindow?()
            }
        )
    }
}

@main
struct MacAppCleanerApp: App {
    private static let mainWindowID = "main"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("MacAppCleaner", id: Self.mainWindowID) {
            MainView()
                .onAppear {
                    appDelegate.onReopenWindow = {
                        openWindow(id: Self.mainWindowID)
                    }
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1080, height: 700)
        .windowResizability(.contentMinSize)
    }
}
