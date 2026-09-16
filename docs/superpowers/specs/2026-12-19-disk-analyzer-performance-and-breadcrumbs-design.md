# Disk Analyzer Performance, Breadcrumb Deduplication & Smooth Scrolling — Design Spec

**Date:** 2026-12-19  
**Trigger:** User report & screenshot showing:
1. Clicking into large folders (e.g., `Library` — 132.96 GB) stalls for a long time.
2. Breadcrumb bar renders duplicate active items (`🏠 admin` repeated 6 times without chevrons).
3. Scrolling and navigating large directories exhibits lag/jank.

---

## 1. Root Cause Analysis

1. **Duplicate Breadcrumbs (`DiskAnalyzerViewModel.navigateInto` + `DiskHierarchyView.breadcrumbBar`)**
   - `navigateInto(item:)` appends `currentRoot` to `navigationHistory` *before* scanning `item.url`, without guarding against concurrent clicks or cancelling in-flight navigation.
   - While a 132 GB scan runs, `currentRoot` remains `admin`. Repeated double-clicks append `admin` (same `UUID`) repeatedly and spawn parallel full scans of `Library`.
   - `breadcrumbBar` keys `ForEach` by `\.element.id` and computes `isCurrent = (item.id == root.id)`, causing every duplicate entry to highlight as current and collapse separators.

2. **Slow Folder Entry (`DiskScannerService` + `DiskAnalyzerViewModel`)**
   - Initial scan of `~` traverses every file inside `~/Library` (132 GB) just to compute a single `Int64`, discarding all subdirectory sizes and children (`children: nil`).
   - Opening `Library` re-walks all 132 GB from scratch; opening `Caches` re-walks again; clicking Back re-scans the parent again.

3. **Scrolling & Click Jank (`AppIconProvider`, `ByteCountFormatter+Ext`, `DiskItemRowView`, `DiskHierarchyView`)**
   - `AppIconView` synchronously invokes `NSWorkspace.shared.icon(forFile:)` on the main thread for every row during scroll (and evicts after 500 entries).
   - `ByteCountFormatter.format(bytes:)` allocates and configures a fresh ObjC `ByteCountFormatter()` on every cell render.
   - `DiskItemRowView` embeds a `GeometryReader` inside every `List` row, triggering multi-pass layout work on every scroll frame.
   - Conflicting `.onTapGesture(count: 2)` + `.onTapGesture` adds a ~300ms double-click disambiguation delay on every single click.
   - `displayedChildren` re-filters on every ViewModel mutation (including changing `selectedItem`), and `ZStack` keeps both Hierarchy and QuickFilter mounted and invalidating simultaneously.

---

## 2. Evaluated Approaches

| Approach | Summary | Decision |
|---|---|---|
| **A. Guard-only Hotfix** | Add `guard !isScanningHierarchy` and deduplicate breadcrumbs. | Rejected — leaves 10–30s folder-open latency and scroll jank unfixed. |
| **B. Single-Pass Tree Index + Instant Progressive Navigation + 120Hz SwiftUI List Optimization** | Build an in-memory multi-level directory index during scans (0ms cached drill-down), progressive immediate listing on cache miss, race-free URL-unique breadcrumb stack, extension-cached icons, pooled `ByteCountFormatter`, `Shape`-based bar (no `GeometryReader`), native `List` selection, memoized filtering. | **Selected** |
| **C. Full AppKit `NSTableView` Rewrite** | Replace SwiftUI lists with custom `NSViewRepresentable` `NSTableView`. | Rejected — high churn/regression risk; SwiftUI `List` already wraps `NSTableView` once per-row bottlenecks are removed. |

---

## 3. Target Design

### 3.1 Core Speed Primitives (`MacAppCleanerKit`)
- **`ByteCountFormatter+Ext.swift`**: Thread-safe cached `ByteCountFormatter` protected by `OSAllocatedUnfairLock` (zero ObjC object allocation per call).
- **`AppIconProvider.swift`**:
  - Increase `countLimit` to `2000`.
  - Add `fastIcon(for url: URL, isDirectory: Bool, size: CGSize)` (and use it in `AppIconView` when `isDirectory` is known):
    - Non-package regular files cache by lowercased file extension via `UTType(filenameExtension:)` + `NSWorkspace.shared.icon(for:)` (zero per-file disk IPC).
    - Standard non-package directories (excluding `.app`/`.framework`/`.bundle` packages and well-known system/user folders like `Desktop`, `Documents`, `Downloads`, `Library`, `Applications`, `Movies`, `Music`, `Pictures`, `Public`) share one cached `NSWorkspace.shared.icon(for: .folder)`.
    - Package bundles and special macOS folders continue using `NSWorkspace.shared.icon(forFile:)`.

### 3.2 Single-Pass Tree Cache & Progressive Scanning (`MacAppCleanerKit`)
- **`DiskItem.swift`**: Add `public let isCalculatingSize: Bool` (defaults to `false`, backward-compatible `Codable` via `decodeIfPresent ?? false`).
- **`DiskScanTreeResult`**: `public struct DiskScanTreeResult: Sendable { public let root: DiskItem; public let nodeIndex: [String: DiskItem] }` keyed by `url.standardizedFileURL.path`.
- **`DiskScannerService.swift`**:
  - `scanDirectoryTree(url:includeHiddenFiles:maxCachedDepth:) async throws -> DiskScanTreeResult`:
    - Performs a single-pass bottom-up traversal (bounded `TaskGroup` concurrency across top-level subdirectories, cooperative `Task.isCancelled` checks, skipping symlinks and virtual/firmlink mounts).
    - Records completed `DiskItem` nodes (with sorted `children`) into `nodeIndex` for every directory up to `maxCachedDepth` (default `3`, capped safely at e.g. `8_000` nodes to bound memory).
    - Existing `scanDirectory(url:maxDepth:includeHiddenFiles:)` delegates to `scanDirectoryTree` (or preserves exact signature & semantics).
  - `scanDirectoryQuick(url:includeHiddenFiles:) throws -> DiskItem`:
    - Instant (<5ms) shallow `contentsOfDirectory` listing returning immediate regular files with real sizes and subdirectories with `size: 0, isCalculatingSize: true` so navigation never blocks the UI on a cache miss.
  - `scanDirectoryProgressive(url:includeHiddenFiles:onPartialUpdate:) async throws -> DiskScanTreeResult`:
    - Immediately emits quick listing, then computes subdirectory trees concurrently and delivers throttled (~120ms) partial `DiskItem` snapshots until final completion.

### 3.3 Bulletproof Navigation & Breadcrumbs (`MacAppCleanerKit`)
- **`DiskNavigationStack.swift`** (pure value type in `MacAppCleanerKit`, 100% unit-testable):
  - Maintains `history: [DiskItem]` and `current: DiskItem?` with strict invariants:
    - All paths in `breadcrumbs` (`history + [current]`) are **strictly unique** by canonical path (`standardizedFileURL.path`).
    - Navigating to the current folder is a no-op.
    - Navigating to a folder already in `history` truncates back to it instead of duplicating.
    - Updating the currently displayed root in-place (progressive size updates or rescan) replaces `current` without ever mutating `history`.
    - `goBack()` pops cleanly; `jumpTo(url:)` slices cleanly.

### 3.4 120Hz Smooth UI (`MacAppCleaner`)
- **`DiskAnalyzerViewModel.swift`**:
  - Stores in-memory `nodeIndexByCacheKey: [String: [String: DiskItem]]` and per-scope `DiskNavigationStack`.
  - Tracks a single `navigationTask: Task<Void, Never>?` cancelled immediately on any new navigation/back/breadcrumb/scope/hidden toggle.
  - Cache hit in `nodeIndex` -> **0ms instant navigation**!
  - Cache miss -> **0ms instant quick listing** via `scanDirectoryQuick` followed by progressive throttled background updates via `scanDirectoryProgressive` (no duplicate pushes, no frozen UI!).
  - Memoizes `displayedChildren: [DiskItem]` (recomputed only when `currentRoot` or `searchText` changes, never on row selection change).
- **`DiskItemRowView.swift`**:
  - Replaces `GeometryReader` with a zero-layout-pass `HorizontalBarShape`.
  - Uses `AppIconView(..., isDirectory: item.isDirectory)` for extension/folder cached icons (zero main-thread IconServices IPC during scroll).
  - Displays a tiny subtle spinner (`ProgressView`) instead of `0 bytes` while `item.isCalculatingSize == true`.
- **`DiskHierarchyView.swift`**:
  - Uses native `List(selection:)` (0ms instant click + Up/Down arrow keys) + `.onTapGesture(count: 2)` (no competing single-tap gesture delay!).
  - Fixes `breadcrumbBar` to key `ForEach` by `item.url.standardizedFileURL.path` and compute `isCurrent = (index == crumbs.count - 1)`.
  - Uses conditional `if viewModel.filterMode == .hierarchy` instead of keeping both lists mounted in `ZStack`.

---

## 4. Verification Strategy
- TDD unit tests for:
  - `ByteCountFormatter` thread-safety & formatting accuracy.
  - `AppIconProvider.fastIcon` caching & extension/folder reuse.
  - `DiskScannerService.scanDirectoryTree` (multi-level `nodeIndex`, accurate sizes, symlink/package safety), `scanDirectoryQuick`, and `scanDirectoryProgressive`.
  - `DiskNavigationStack` (rapid repeated pushes of same folder -> zero duplicate breadcrumbs, back/jump invariants, in-place progressive update without duplicating history).
- Full `swift test && swift build && git status -sb`.
