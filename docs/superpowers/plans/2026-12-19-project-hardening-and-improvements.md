# MacAppCleaner — Hardening & Improvements Implementation Plan

**Design Spec:** [2026-12-19-project-hardening-and-improvements-design.md](file:///Users/admin/Documents/Projects/mac-app-cleaner/docs/superpowers/specs/2026-12-19-project-hardening-and-improvements-design.md)

## Execution Rules
- Single-flow sequential execution per `.agent/AGENTS.md`.
- Strict RED-GREEN-REFACTOR TDD for Tasks 41–44.
- Track progress in `docs/plans/task.md` (Tasks 41–46).
- Leave changes uncommitted for user confirmation.

---

### Task 41: Shared Primitives — `ProcessRunner` & `FileSizeCalculator` (TDD)
- [ ] Write failing tests `Tests/MacAppCleanerTests/ProcessRunnerTests.swift` (stdout/stderr/exit code, >256KB concurrent output without deadlock, task cancellation).
- [ ] Implement `Sources/MacAppCleanerKit/Services/ProcessRunner.swift` and verify green.
- [ ] Write failing tests `Tests/MacAppCleanerTests/FileSizeCalculatorTests.swift` (allocated vs logical, `.app` package bundle counted, symlink skipped, `skipPaths`, `skipHiddenFiles`).
- [ ] Implement `Sources/MacAppCleanerKit/Services/FileSizeCalculator.swift` and verify green.

### Task 42: Security & Safety Hardening (TDD)
- [ ] Expand `SafetyGuardTests.swift` -> harden `SafetyGuardService.swift`.
- [ ] Add `TrashService` tests (AppleScript escaping, control char rejection, protected paths, no `removeItem` fallback) -> harden `TrashService.swift`.
- [ ] Expand `AppProcessManagerTests.swift` with `TerminatableProcess` mock -> fix `force: false` escalation in `AppProcessManager.swift`.
- [ ] Expand `SafeLibraryRemovalServiceTests.swift` -> inject `commandRunner`/`executableFinder`, validate package names, pass `--`, stop Ollama manifest-only deletion.

### Task 43: Core Scanners Accuracy & Performance (TDD)
- [ ] Expand `DiskScannerTests.swift` -> refactor `DiskScannerService.swift` to use `FileSizeCalculator`, skip virtual mounts/symlinks, bound `TaskGroup`, respect cancellation in `findLargeFiles`.
- [ ] Expand `ResidualScannerTests.swift` -> add `FileCategory.applicationScripts` (+ `AppDetailView` color), upgrade `ResidualScanner.swift` (Group Containers, plist variants, system `/Library`, short-name guard, `SafetyGuardService`, `FileSizeCalculator`, sort desc).
- [ ] Expand `AppDiscoveryTests.swift` -> add injectable `searchDirectories`, 1-level nested `.app` discovery, symlink dedup, bounded concurrent sizing, `.unknown` default & FAT64 detection.

### Task 44: Library Scanners & Platform Helpers (TDD)
- [ ] Expand `DeveloperPackageScannerTests.swift` & `AIModelScannerTests.swift`.
- [ ] Fix `NodePackageScanner`, `PythonPackageScanner`, `HomebrewScanner`, `AIModelScanner`.
- [ ] Replace duplicated size calculators in `MacOSFrameworkScanner`, `AudioPluginScanner`, `QuickLookScanner`.
- [ ] Modernize `AppIconProvider` drawing API and dynamic bundle ID in `PermissionManager`.

### Task 45: ViewModel Race Fixes & UI Reliability
- [ ] Fix `WindowConfigurator` to use `makeCoordinator()`.
- [ ] Add cancellation & staleness guards in `AppUninstallerViewModel`, `LibraryManagerViewModel`, and `DiskAnalyzerViewModel`.
- [ ] Trigger initial residual/dependency scan when cached items are loaded in `AppListView` and `LibraryManagerView`.
- [ ] Add confirmation dialog, hover trash action, context menu, and error alerts in `DiskItemRowView`, `DiskHierarchyView`, and `QuickFilterView`.
- [ ] Use `CFBundleShortVersionString` in `MainView.swift`.
- [ ] Run `swift test && swift build`.

### Task 46: Structured Code Review, Auto-Fix & Final Verification
- [ ] Inspect `git diff --stat` and `git diff` across all changes.
- [ ] Classify findings as Critical / Important / Minor with `file:line`.
- [ ] Fix all Critical and Important issues (plus trivial safe Minor fixes) with regression tests.
- [ ] Update `docs/plans/task.md` and run final `swift test && swift build && git status -sb`.
