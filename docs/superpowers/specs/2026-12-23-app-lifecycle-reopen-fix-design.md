# App Lifecycle & Reopen Fix Design

- **Date:** 2026-12-23
- **Status:** Approved (autonomous selection via `/auto-dev`)
- **Affected files:**
  - `Sources/MacAppCleanerKit/Helpers/AppLifecycleCoordinator.swift` (new)
  - `Sources/MacAppCleaner/MacAppCleanerApp.swift` (modified)
  - `Tests/MacAppCleanerTests/AppLifecycleCoordinatorTests.swift` (new)

## 1. Problem Statement & Verified Root Cause

After closing `MacAppCleaner`'s window (red traffic light button or `Cmd+W`), clicking the Dock icon, Spotlight, or Finder no longer brings up a window. Users must Quit or Force Quit the app to reopen it.

Live evidence collected via `systematic-debugging`:
- Unified logs for PID `20121` at `16:22:21`–`16:22:23` showed six consecutive `RECEIVED:(aevt,rapp)` (`kAEReopenApplication`) AppleEvents from the Dock. Each called `SLSSetFrontProcessWithInfo(window=0)` and `order all windows front`, but 0 app windows existed.
- `sample 70176 1` confirmed the main thread was completely idle in `NSApplication run` → `mach_msg2_trap` (no hang or deadlock).
- `CGWindowListCopyWindowInfo` showed 0 application windows (only 4 system `1920x30` windows), and AppKit logged `_kLSApplicationWouldBeTerminatedByTALKey=1`.

Root causes in `Sources/MacAppCleaner/MacAppCleanerApp.swift`:
1. Uses SwiftUI `WindowGroup { MainView() }` with no `NSApplicationDelegate`. macOS defaults `applicationShouldTerminateAfterLastWindowClosed(_:)` to `false`, leaving the process alive with 0 windows.
2. No `applicationShouldHandleReopen(_:hasVisibleWindows:)` handler exists to deminiaturize/orderFront an existing main window or reopen the SwiftUI window scene.
3. `MacAppCleanerApp.init()` accesses `NSApplication.shared` prematurely before `App.main()` completes initialization.

## 2. Considered Approaches

| Option | Description | Trade-offs |
| --- | --- | --- |
| **A** | Only return `true` from `applicationShouldTerminateAfterLastWindowClosed(_:)` | Fixes the dead-app-in-Dock issue when closed normally, but does not handle minimized/hidden windows or unexpected zero-window reopen events. |
| **B** | Keep process alive on close and only implement `applicationShouldHandleReopen` | Still leaves a single-window utility app running idle in RAM/Dock after closing its only window. |
| **C (Selected)** | Defense-in-depth: `AppDelegate` returns `true` for `applicationShouldTerminateAfterLastWindowClosed`, handles `applicationShouldHandleReopen` (deminiaturize/orderFront main window or invoke `openWindow(id:)` fallback), switches `WindowGroup` to `Window("MacAppCleaner", id: "main")`, and moves `applicationIconImage` setup into `applicationDidFinishLaunching(_:)`. | Matches native macOS single-window utility conventions (like Disk Utility / AppCleaner), guarantees reopen works in every state (minimized, hidden, or 0 windows), and isolates pure logic for unit testing. |

## 3. Architecture & Testability

To keep lifecycle logic unit-testable in `MacAppCleanerTests` (which imports `MacAppCleanerKit`, not the executable target):

- `Sources/MacAppCleanerKit/Helpers/AppLifecycleCoordinator.swift`:
  - `@MainActor public protocol ReopenableWindow: AnyObject` (`canBecomeMain`, `isMiniaturized`, `deminiaturize(_:)`, `makeKeyAndOrderFront(_:)`).
  - `extension NSWindow: ReopenableWindow {}`.
  - `@MainActor public enum AppLifecycleCoordinator`:
    - `public static let shouldTerminateAfterLastWindowClosed: Bool = true`
    - `public static func handleReopen(windows: [any ReopenableWindow], hasVisibleWindows: Bool, activate: () -> Void, openMainWindow: () -> Void) -> Bool`
- `Sources/MacAppCleaner/MacAppCleanerApp.swift`:
  - `@MainActor final class AppDelegate: NSObject, NSApplicationDelegate` wiring `applicationDidFinishLaunching`, `applicationShouldTerminateAfterLastWindowClosed`, and `applicationShouldHandleReopen` to `AppLifecycleCoordinator`.
  - Switches `WindowGroup` to `Window("MacAppCleaner", id: Self.mainWindowID)` and registers `appDelegate.onReopenWindow = { openWindow(id: Self.mainWindowID) }` in `.onAppear`.
  - Preserves existing `.windowStyle(.titleBar)`, `.windowToolbarStyle(.unified)`, `.defaultSize(width: 1080, height: 700)`, and `.windowResizability(.contentMinSize)`.

## 4. Compatibility & Concurrency Notes

- Targets macOS 14.0+ (`Package.swift` `.macOS(.v14)`), where `Window(_:id:)` and `openWindow(id:)` are natively supported.
- Uses Swift 6 strict concurrency (`@MainActor` isolation across `ReopenableWindow`, `AppLifecycleCoordinator`, `AppDelegate`, and unit tests).
