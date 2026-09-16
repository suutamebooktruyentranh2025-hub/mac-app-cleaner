# MacAppCleaner — Project Hardening & Improvements Design Spec

**Date:** 2026-12-19  
**Scope:** End-to-end audit and hardening pass across `MacAppCleanerKit` and `MacAppCleaner`.

---

## 1. Audit Summary

Full review of the repository (`Package.swift`, `MacAppCleanerKit`, `MacAppCleaner`, `Tests`, and build scripts) identified concrete issues across four areas:

### 1.1 Security & Safety
- **`SafetyGuardService.swift`**: Missed macOS symlinked system paths (`/etc`, `/var/vm`, `/var/db`, `/dev`, `/System/Volumes/Data`), root/user container directories themselves (`/`, `/Applications`, `/Library`, `/Users`, `/Volumes`, `$HOME`, `~/Library`, `~/Desktop`, `~/Documents`, `~/Downloads`, `~/.gnupg`), and did not resolve parent symlinks.
- **`TrashService.swift`**:
  - Built AppleScript string `"POSIX file \"\(url.path)\""` without escaping backslashes/quotes or rejecting control characters (AppleScript injection risk).
  - Fell back to permanent `FileManager.default.removeItem(at:)` on permission errors inside the user home directory, violating the Safe Trash Protocol.
- **`AppProcessManager.swift`**: `terminateProcesses(_:force:)` escalated to `forceTerminate()` even when `force == false`.
- **`SafeLibraryRemovalService.swift`**:
  - Passed raw package names to `brew`, `npm`, and `pip` without validating against leading `-` / control chars or adding `--`.
  - On `ollama rm` failure, silently trashed only the tiny manifest file, leaving multi-GB blobs orphaned.

### 1.2 Concurrency & Deadlocks
- **`HomebrewScanner.swift` & `SafeLibraryRemovalService.swift`**: Read stdout/stderr pipes sequentially before `waitUntilExit()` (classic pipe buffer deadlock when output exceeds 64 KB) and lacked cooperative `Task` cancellation.
- **`AppUninstallerViewModel.swift` & `LibraryManagerViewModel.swift`**: Rapidly switching selection allowed stale async scans / `brew uses` calls to overwrite newer UI state.
- **`DiskAnalyzerViewModel.swift`**: `ensureLargeFilesScanned` lacked task cancellation and cache-key guards when toggling scope or hidden files mid-scan.
- **`WindowConfigurator.swift`**: Held `SplitViewDelegateCoordinator` as a stored property instead of using `makeCoordinator()`.

### 1.3 Scanner Accuracy & Performance
- **`DiskScannerService.swift`**:
  - Passed `.skipsPackageDescendants` when calculating directory sizes, causing `.app`, `.framework`, and other package bundles to report near-zero sizes.
  - Used `fileExists(atPath:isDirectory:)` which follows symlinks (risk of counting external trees or infinite loops).
  - Unbounded `withTaskGroup` over subdirectories; did not skip virtual/firmlink mount paths (`/System/Volumes/Data`, `/Volumes`, `/dev`, etc.).
  - `findLargeFiles` ignored `Task.isCancelled` and did not skip symlinks or virtual volumes.
- **`ResidualScanner.swift`**:
  - Missed `<TEAMID>.<bundleID>` / `group.<bundleID>` Group Containers, `<bundleID>.*.plist` Preferences/LaunchAgents variants, `Application Scripts`, and system `/Library` residuals.
  - Matched arbitrary short app names (`< 3` chars) risking false positives.
  - Did not filter candidates through `SafetyGuardService`.
- **`AppDiscoveryService.swift`**:
  - Ignored 1-level nested `.app` bundles (e.g., `/Applications/Utilities/*.app` or `/System/Applications/Utilities/*.app`).
  - Serial size calculation made discovery slow (~4.3s in unit test).
  - Defaulted missing `CFBundleExecutable` to `.arm64` instead of `.unknown` and omitted FAT64 magic numbers.
- **Library scanners**:
  - `NodePackageScanner` ignored scoped packages (`@scope/pkg`).
  - `PythonPackageScanner` double-counted `.dist-info` when no package folder matched, parsed `METADATA` past the header blank line, and ignored `top_level.txt` / underscore normalization.
  - `HomebrewScanner` picked `versions.first` instead of the highest version.
  - `AIModelScanner` leaked real `~/.lmstudio/models` and `~/jan/models` when custom paths were injected, and only cast `config["size"]` as `Int64`.
- **Platform helpers**:
  - `AppIconProvider` used deprecated `lockFocus()` / `unlockFocus()`.
  - `PermissionManager.resetTCCPermissions()` hardcoded `"com.macappcleaner.app"`.

### 1.4 UI Reliability
- **`QuickFilterView.swift`**: Clicking Trash immediately trashed files without confirmation.
- **`DiskHierarchyView.swift` / `DiskItemRowView.swift`**: No hover trash action or context menu, and errors in `DiskAnalyzerViewModel` only updated `statusMessage` instead of alerting the user.
- **`AppListView.swift` / `LibraryManagerView.swift`**: When loaded from cache on startup, residual scan / reverse dependency check did not run for the initially selected item.
- **`MainView.swift`**: Hardcoded `"v1.0"` instead of reading `CFBundleShortVersionString`.

---

## 2. Evaluated Approaches

| Approach | Summary | Pros | Cons | Decision |
|---|---|---|---|---|
| **A. Minimal Security Hotfix** | Only patch `SafetyGuardService`, `TrashService`, and `SafeLibraryRemovalService`. | Smallest diff. | Leaves `.skipsPackageDescendants` sizing bug, pipe deadlocks, ViewModel races, and destructive one-click trash unfixed. | Rejected |
| **B. Comprehensive Hardening + Accuracy/Performance + UI Reliability** | Introduce `ProcessRunner` and `FileSizeCalculator`, harden safety/trash/process/removal services, upgrade core & library scanners, fix ViewModel races & UI confirmations with full TDD. | Highest user impact, removes duplication, fixes real data-loss and sizing bugs, keeps public API compatible. | Moderate scoped diff across core and UI. | **Selected** |
| **C. Full Architectural Rewrite** | Replace ViewModels with TCA/actors and rebuild SwiftUI views. | Potentially cleaner greenfield architecture. | High regression risk, violates YAGNI, unnecessary churn. | Rejected |

---

## 3. Target Architecture

### 3.1 New Shared Primitives (`MacAppCleanerKit/Services`)
- **`ProcessRunner`**: Async Swift 6-safe subprocess runner with concurrent stdout/stderr draining via `DispatchGroup` + `OSAllocatedUnfairLock` and cooperative cancellation via `withTaskCancellationHandler`. Returns `ProcessResult` (`terminationStatus`, `stdout`, `stderr`, decoded string accessors).
- **`FileSizeCalculator`**: Single source of truth for file/directory sizing supporting `.allocated` and `.logical` metrics, `skipHiddenFiles`, `skipPaths`, cooperative `Task.isCancelled` checks, **never** passing `.skipsPackageDescendants`, and never following symlinks.

### 3.2 Hardening & Upgrades
- **`SafetyGuardService`**: Adds symlinked system prefixes, exact protected root/user containers, `~/.gnupg`, and symlink-aware `candidatePaths(for:)`.
- **`TrashService`**: Strict `escapeForAppleScript(_:)` validation/escaping; removes permanent `removeItem` fallback.
- **`AppProcessManager`**: `TerminatableProcess` protocol for deterministic testing; respects `force: false` strictly.
- **`SafeLibraryRemovalService`**: Injectable `commandRunner`/`executableFinder` defaulting to `ProcessRunner.run`; package-name validation + `--` delimiters; refuses partial manifest deletion for Ollama.
- **`DiskScannerService` / `ResidualScanner` / `AppDiscoveryService`**: Adopt `FileSizeCalculator`, bounded `TaskGroup` concurrency, symlink safety, deeper residual matching (+ `FileCategory.applicationScripts`), and nested `.app` discovery.
- **Library scanners & helpers**: Fix scoped npm, Python metadata/double-count/`top_level.txt`, Homebrew version ordering & `ProcessRunner`, AIModelScanner test isolation & `NSNumber`, `AppIconProvider` modern drawing API, and `PermissionManager` dynamic bundle ID.
- **ViewModels & UI**: Task-cancellation-safe selection and large-file scanning, `makeCoordinator()` in `WindowConfigurator`, confirmation + error alerts in Disk Analyzer, hover trash + context menu, initial cached-item scanning, and dynamic version badge in `MainView`.

---

## 4. Verification Strategy
- Strict RED-GREEN-REFACTOR TDD for Tasks 41–44 (`swift test --filter <TestClass>` before and after each fix).
- Baseline verification: `swift test && swift build`.
- Structured review of `git diff --stat` and `git diff` (Task 46) with auto-fix of all Critical and Important findings plus regression tests.
- Final chained command: `swift test && swift build && git status -sb`.
