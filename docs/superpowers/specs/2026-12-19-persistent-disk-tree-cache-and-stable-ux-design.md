# Persistent Disk Tree Cache & Stable Non-Jumping Progressive UX — Design Spec

**Date:** 2026-12-19  
**Problem Statement:**
1. `AppCacheService` currently persists only the single root `DiskItem` (`disk_root_<scope>_cache.json`), discarding the multi-level `nodeIndex` on app restart. Every cold launch therefore causes cache misses when opening subfolders like `Library`, `Documents`, or `Caches`.
2. When opening an uncached folder with many subfolders, `scanDirectoryProgressive` re-sorts all rows every 120ms as individual subfolders finish, causing rows to jump around under the user's cursor/scroll position ("vừa load thêm các folder").
3. Pressing Refresh (`↻`) while inside a subfolder resets navigation back to root and rescans the entire disk/home directory.

---

## 1. Evaluated Approaches

| Approach | Summary | Decision |
|---|---|---|
| **A. Blocking Spinner Until Complete** | Hide children until all subfolders finish sizing. | Rejected — brings back 10–30s wait on uncached folders and still loses cache on restart. |
| **B. Persistent Multi-Level Disk Tree Cache + Stable In-Place Updates + Background Index Warmup** | Persist `DiskScanTreeResult` (`root` + `nodeIndex` up to depth 4) in `AppCacheService`; keep row order stable during progressive sizing with a calm determinate progress strip and sort once upon completion; prewarm legacy root-only caches silently in background; make `↻` refresh current folder. | **Selected** |
| **C. SQLite + FSEvents Background Daemon** | Continuously index the entire APFS volume via FSEvents. | Rejected — high complexity, battery overhead, YAGNI. |

---

## 2. Target Design

### 2.1 Persistent Tree Cache (`AppCacheService`)
- Make `DiskScanTreeResult: Codable` (`root: DiskItem`, `nodeIndex: [String: DiskItem]`).
- Add to `AppCacheService`:
  - `saveDiskTree(_ tree: DiskScanTreeResult, scope: String = "home")` -> writes `disk_tree_<scope>_cache.json` atomically on background `.utility` priority AND updates legacy `disk_root_<scope>_cache.json` for backward compatibility.
  - `loadCachedDiskTree(scope: String = "home") -> (tree: DiskScanTreeResult, date: Date)?`:
    - Loads `disk_tree_<scope>_cache.json` if present.
    - Falls back to `disk_root_<scope>_cache.json` (wrapping `[rootPath: root]`) for seamless migration from older versions.

### 2.2 Stable Non-Jumping Progressive Scan (`DiskScannerService`)
- Add `public struct DiskScanProgress: Sendable`:
  - `public let snapshot: DiskItem`
  - `public let completedCount: Int`
  - `public let totalCount: Int`
  - `public var fraction: Double` (`totalCount > 0 ? Double(completedCount) / Double(totalCount) : 1.0`)
- Update `scanDirectoryProgressive`:
  - Keep existing `onPartialUpdate: (@Sendable (DiskItem) -> Void)? = nil` compatible AND add `onProgress: (@Sendable (DiskScanProgress) -> Void)? = nil` (or overload cleanly).
  - **CRITICAL UX FIX (No Row Jumping):**
    - While `stillCalculating == true`, build snapshots in **STABLE deterministic order** (original fixed order of immediate files + subdirectories) updating each folder's `size` and `isCalculatingSize = false` **in-place** without reshuffling rows!
    - Perform **ONE final sort** descending by `size` only on the completed `finalRoot` when all subdirectories finish!
  - Increase default `maxCachedDepth` to `4` (covering `~ -> Library -> Application Support -> AppName -> Subfolder`, capped safely at `maxIndexedNodes = 6_000` to keep cache JSON fast and compact).

### 2.3 ViewModel Persistence, Background Warmup & Smart Refresh (`DiskAnalyzerViewModel`)
- On `init()`: load persisted `DiskScanTreeResult` (including full `nodeIndex`!) for each scope/hidden key so clicking into `Library`, `Caches`, `Application Support`, `Documents`, `Downloads`, `Projects` is **0ms INSTANT even right after restarting the app**!
- Track `public var scanCompletedCount: Int = 0` and `public var scanTotalCount: Int = 0` for the determinate progress bar.
- Whenever a subfolder is scanned on cache miss (e.g., depth 5+) or refreshed or an item is trashed, merge its `nodeIndex` and **persist the updated `DiskScanTreeResult` to disk** via `cacheService.saveDiskTree(...)` (skipping oversized trees safely via node cap).
- **Silent Legacy Warmup**: If startup loaded a legacy root-only cache (`nodeIndex.count <= 1`), kick off a low-priority background `prewarmTask` (`Task.detached(priority: .background)`) to build & persist the multi-level `nodeIndex` silently without touching the active UI (unless user is still at root and done).
- **Smart Refresh (`refreshCurrentView()`)**:
  - When inside a subfolder (`!navigationHistory.isEmpty`), clicking `↻` refreshes ONLY the current subfolder (keeping breadcrumb position & persisting updated subtree) instead of resetting back to `~`.
  - When at root, clicking `↻` performs a full `scan(force: true)` and persists the fresh tree.

### 2.4 Calm Determinate Progress Strip & Cache Info UI (`DiskHierarchyView`)
- While `viewModel.isScanningHierarchy && viewModel.scanTotalCount > 0`, show a sleek thin linear `ProgressView(value: ...)` right beneath the breadcrumb bar + `"Đang tính dung lượng: X / Y thư mục (dữ liệu sẽ được lưu cache cho lần mở sau)"`.
- In the bottom status bar, display cache timestamp clearly when loaded from cache (e.g., `"Đã lưu bộ nhớ đệm • 20:35 • Mở thư mục tức thì"`) so the user has full transparency into caching.

---

## 3. Verification Strategy
- TDD tests in `AppCacheServiceTests.swift` for `saveDiskTree` / `loadCachedDiskTree` (full round-trip + legacy fallback).
- TDD tests in `DiskScannerTests.swift` verifying:
  - Partial snapshots emitted by `scanDirectoryProgressive` preserve **identical row order** across intermediate updates (zero row jumping!) and sort descending on final completion.
  - `DiskScanProgress` reports monotonically increasing `completedCount` up to `totalCount`.
- Full `swift test && swift build && git status -sb`.
