# Disk Analyzer Performance, Breadcrumbs & Smooth Scrolling — Implementation Plan

**Spec:** [2026-12-19-disk-analyzer-performance-and-breadcrumbs-design.md](file:///Users/admin/Documents/Projects/mac-app-cleaner/docs/superpowers/specs/2026-12-19-disk-analyzer-performance-and-breadcrumbs-design.md)

### Task 47: Fast Primitives — `ByteCountFormatter` & `AppIconProvider` (TDD)
- [ ] Add failing tests for `AppIconProvider.fastIcon(for:isDirectory:size:)` (same icon instance reused across different regular files sharing an extension and across standard non-package directories; distinct icons for `.app` bundles) and concurrent `ByteCountFormatter.format(bytes:)`.
- [ ] Optimize `ByteCountFormatter+Ext.swift` with `OSAllocatedUnfairLock`-guarded shared formatter.
- [ ] Optimize `AppIconProvider.swift` with `countLimit = 2000` and `fastIcon(for:isDirectory:size:)`.

### Task 48: Single-Pass Tree Cache & Progressive Scanning in `DiskScannerService` (TDD)
- [ ] Add failing tests in `DiskScannerTests.swift` for `scanDirectoryTree` (populates `nodeIndex` up to `maxCachedDepth` with sorted children & accurate sizes including `.app` bundles), `scanDirectoryQuick` (marks folders `isCalculatingSize == true`, files with exact size), and `scanDirectoryProgressive` (delivers partial updates + final `DiskScanTreeResult`).
- [ ] Add backward-compatible `isCalculatingSize: Bool = false` to `DiskItem.swift`.
- [ ] Implement `DiskScanTreeResult`, `scanDirectoryTree`, `scanDirectoryQuick`, and `scanDirectoryProgressive` in `DiskScannerService.swift`.

### Task 49: Bulletproof `DiskNavigationStack` (TDD)
- [ ] Create `Tests/MacAppCleanerTests/DiskNavigationStackTests.swift` verifying:
  - Navigating into the same folder 6 times rapidly never duplicates breadcrumbs.
  - Navigating into a folder already in history jumps back cleanly.
  - Replacing `current` during progressive updates never duplicates history.
  - `goBack()` and `jumpTo(url:)` maintain strictly unique breadcrumbs.
- [ ] Implement `Sources/MacAppCleanerKit/Models/DiskNavigationStack.swift`.

### Task 50: Wire ViewModel & 120Hz Smooth SwiftUI Views
- [ ] Refactor `DiskAnalyzerViewModel.swift` to use `DiskNavigationStack`, `nodeIndexByCacheKey`, single cancelled `navigationTask`, progressive streaming on cache miss, and memoized `displayedChildren`.
- [ ] Update `AppIconView.swift` to accept optional `isDirectory: Bool? = nil` and call `fastIcon`.
- [ ] Optimize `DiskItemRowView.swift`: remove `GeometryReader` (use `HorizontalBarShape`), show inline spinner when `item.isCalculatingSize`, pass `isDirectory`.
- [ ] Optimize `DiskHierarchyView.swift`: fix `breadcrumbBar` (`id: \.element.url.standardizedFileURL.path`, `isCurrent = index == crumbs.count - 1`), native `List(selection:)` + double-click (no 300ms single-tap lag) + Enter/⌘↑ keyboard navigation, conditional mode rendering instead of mounted `ZStack`, use `viewModel.displayedChildren`.

### Task 51: Phase 3 Code Review, Auto-Fix & Final Verification
- [ ] Inspect `git diff --stat` and `git diff` across all modified/new files.
- [ ] Fix all Critical/Important findings + add regression tests.
- [ ] Run `swift test && swift build && git status -sb`.
- [ ] Update `docs/plans/task.md` and present concise Vietnamese summary.
