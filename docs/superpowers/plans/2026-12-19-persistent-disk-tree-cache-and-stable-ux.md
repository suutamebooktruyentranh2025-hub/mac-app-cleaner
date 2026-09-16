# Persistent Disk Tree Cache & Stable Non-Jumping UX — Implementation Plan

### Task 52: Persist `DiskScanTreeResult` in `AppCacheService` (TDD)
- [ ] Write failing tests in `AppCacheServiceTests.swift` for `saveDiskTree` / `loadCachedDiskTree` (multi-level `nodeIndex` round-trip + scope segregation + legacy fallback from `disk_root_*_cache.json`).
- [ ] Make `DiskScanTreeResult` conform to `Codable` and implement `saveDiskTree` / `loadCachedDiskTree` in `AppCacheService.swift`.

### Task 53: Stable Non-Jumping Progressive Scan & `DiskScanProgress` (TDD)
- [ ] Write failing tests in `DiskScannerTests.swift` verifying intermediate partial snapshots maintain **stable row order** (zero re-sorting while calculating), report `DiskScanProgress(completedCount/totalCount)`, and sort descending by size once on completion.
- [ ] Implement `DiskScanProgress` and stable in-place snapshot ordering in `DiskScannerService.swift`.

### Task 54: ViewModel Persistence, Background Warmup & Smart Refresh
- [ ] Update `DiskAnalyzerViewModel.swift` to load/save full `DiskScanTreeResult` across restarts, persist newly discovered deep subtrees, track `scanCompletedCount`/`scanTotalCount`, silently prewarm legacy root-only caches in background, and add `refreshCurrentDirectory()`.

### Task 55: Calm Determinate Progress Strip & Cache Status Bar
- [ ] Update `DiskHierarchyView.swift` to show a sleek determinate progress bar below the breadcrumb bar while scanning, wire `↻` to `refreshCurrentDirectory()`, and show cache timestamp in the bottom status bar.

### Task 56: Phase 3 Code Review, Auto-Fix & Final Verification
- [ ] Inspect `git diff --stat` and `git diff` for concurrency, persistence size bounds, and UX edge cases.
- [ ] Fix any Critical/Important issues + add regression tests.
- [ ] Run `swift test && swift build && git status -sb` and update `docs/plans/task.md`.
