# App Lifecycle & Reopen Fix Implementation Plan

- **Spec:** [2026-12-23-app-lifecycle-reopen-fix-design.md](../specs/2026-12-23-app-lifecycle-reopen-fix-design.md)
- **Date:** 2026-12-23

## Ordered Steps

1. **RED — Write Failing Unit Tests**
   - Create `Tests/MacAppCleanerTests/AppLifecycleCoordinatorTests.swift` testing:
     - `shouldTerminateAfterLastWindowClosed` is `true`.
     - Reopen restores miniaturized main window (`deminiaturize`, `makeKeyAndOrderFront`, `activate`, no `openMainWindow`, returns `false`).
     - Reopen brings hidden non-miniaturized main window to front (`makeKeyAndOrderFront`, `activate`, no `deminiaturize`, no `openMainWindow`, returns `false`).
     - Reopen opens a new window when only non-main windows exist (`canBecomeMain == false`, calls `openMainWindow` and `activate`, returns `true`).
     - Reopen opens a new window when no windows exist (calls `openMainWindow` and `activate`, returns `true`).
     - Reopen with visible windows activates without reopening or deminiaturizing (returns `true`).
   - Run `swift test --filter AppLifecycleCoordinatorTests` and verify it fails (RED).

2. **GREEN — Implement Coordinator & AppDelegate**
   - Create `Sources/MacAppCleanerKit/Helpers/AppLifecycleCoordinator.swift`.
   - Update `Sources/MacAppCleaner/MacAppCleanerApp.swift`:
     - Add `@MainActor final class AppDelegate: NSObject, NSApplicationDelegate`.
     - Move `NSApp.applicationIconImage = AppBrandIcon.image` to `applicationDidFinishLaunching(_:)`.
     - Wire `applicationShouldTerminateAfterLastWindowClosed` and `applicationShouldHandleReopen` to `AppLifecycleCoordinator`.
     - Switch `WindowGroup` to `Window("MacAppCleaner", id: Self.mainWindowID)` and register `onReopenWindow`.
   - Run `swift test && swift build` and verify all tests pass.

3. **Review Diff**
   - Inspect `git diff --stat`, `git diff`, and newly created files for Swift 6 concurrency correctness, edge cases, and test coverage.
   - Classify findings as Critical / Important / Minor with `file:line` references.

4. **Auto-Fix & Final Verification**
   - Fix any Critical/Important findings and add regression tests if needed.
   - Run `swift test && ./scripts/build-app.sh && git status -sb`.
   - Leave `git commit` ready for user confirmation (do not auto-commit or overwrite `/Applications/MacAppCleaner.app`).
