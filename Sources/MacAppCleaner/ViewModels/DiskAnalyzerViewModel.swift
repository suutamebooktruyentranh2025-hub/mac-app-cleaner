import Foundation
import SwiftUI
import MacAppCleanerKit

@MainActor
@Observable
public final class DiskAnalyzerViewModel {
    public var currentRoot: DiskItem?
    public var selectedItem: DiskItem?
    public var navigationHistory: [DiskItem] = []
    public private(set) var displayedChildren: [DiskItem] = []
    public var isScanningHierarchy: Bool = false
    public var isScanningLargeFiles: Bool = false
    public var isPrewarmingCache: Bool = false
    public var scanCompletedCount: Int = 0
    public var scanTotalCount: Int = 0
    public var isScanning: Bool { isScanningHierarchy || isScanningLargeFiles }
    public var filterMode: FilterMode = .hierarchy
    public var minSizeFilter: Int64 = 500 * 1024 * 1024 // 500MB
    public var statusMessage: String = ""
    public var scanScope: ScanScope = .userHome
    public var showHiddenFiles: Bool = false
    public var diskStorageInfo: DiskStorageInfo?
    public var searchText: String = "" {
        didSet {
            if searchText != oldValue {
                recomputeDisplayedChildren()
            }
        }
    }
    public var errorMessage: String?
    public var showErrorAlert: Bool = false
    public var itemPendingTrash: DiskItem?

    private static let showHiddenFilesKey = "DiskAnalyzer.showHiddenFiles"
    private static let maxPersistedNodes = 6_000

    private var currentCacheKey: String {
        scanScope.cacheKey + (showHiddenFiles ? "_hidden" : "")
    }

    public enum FilterMode: String, CaseIterable, Sendable {
        case hierarchy = "Cây thư mục"
        case largeFiles = "Tệp lớn (>500MB)"
        case hugeFiles = "Tệp khổng lồ (>2GB)"
    }

    public enum ScanScope: String, CaseIterable, Identifiable, Sendable {
        case userHome = "Thư mục cá nhân (~)"
        case systemRoot = "Toàn bộ ổ đĩa (/)"

        public var id: String { rawValue }

        public var icon: String {
            switch self {
            case .userHome: return "house.fill"
            case .systemRoot: return "internaldrive.fill"
            }
        }

        public var cacheKey: String {
            switch self {
            case .userHome: return "home"
            case .systemRoot: return "system"
            }
        }
    }

    private let scannerService = DiskScannerService.shared
    private let trashService = TrashService.shared
    private let cacheService = AppCacheService.shared

    public var lastCachedDate: Date?
    private var cachedRoots: [String: DiskItem] = [:]
    private var cachedRootDates: [String: Date] = [:]
    private var nodeIndexByCacheKey: [String: [String: DiskItem]] = [:]
    private var cachedLargeFiles: [String: [DiskItem]] = [:]
    private var navigationStacks: [ScanScope: DiskNavigationStack] = [:]
    private var selectedItems: [ScanScope: DiskItem] = [:]
    private var navigationTask: Task<Void, Never>?
    private var navigationGeneration: UInt64 = 0
    private var prewarmTask: Task<Void, Never>?
    private var largeFilesTask: Task<Void, Never>?

    public var breadcrumbs: [DiskItem] {
        activeStack.breadcrumbs
    }

    private var activeStack: DiskNavigationStack {
        get { navigationStacks[scanScope] ?? DiskNavigationStack(root: currentRoot) }
        set { navigationStacks[scanScope] = newValue }
    }

    public var largeFiles: [DiskItem] {
        let minBytes: Int64 = (filterMode == .hugeFiles) ? (2 * 1024 * 1024 * 1024) : (500 * 1024 * 1024)
        var files = (cachedLargeFiles[currentCacheKey] ?? []).filter { $0.size >= minBytes }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            files = files.filter {
                $0.name.localizedCaseInsensitiveContains(query) || $0.url.path.localizedCaseInsensitiveContains(query)
            }
        }
        return files
    }

    public init() {
        self.showHiddenFiles = UserDefaults.standard.bool(forKey: Self.showHiddenFilesKey)
        let initialScope = ScanScope.userHome
        let initialKey = initialScope.cacheKey + (showHiddenFiles ? "_hidden" : "")

        // Fast (<1ms) synchronous root load for instant first-frame UI; hydrate heavy multi-level nodeIndex asynchronously off MainActor.
        if let rootCached = cacheService.loadCachedDiskRoot(scope: initialKey) {
            cachedRoots[initialKey] = rootCached.item
            cachedRootDates[initialKey] = rootCached.date
            nodeIndexByCacheKey[initialKey] = [rootCached.item.url.standardizedFileURL.path: rootCached.item]

            let stack = DiskNavigationStack(root: rootCached.item)
            navigationStacks[initialScope] = stack
            self.currentRoot = stack.current
            self.navigationHistory = stack.history
            self.selectedItem = rootCached.item.children?.first
            self.lastCachedDate = rootCached.date
            recomputeDisplayedChildren()
        }

        let initialURL = FileManager.default.homeDirectoryForCurrentUser
        self.diskStorageInfo = scannerService.getStorageInfo(for: initialURL)

        // Hydrate full multi-level persisted tree index off MainActor without blocking startup
        hydratePersistedTreeAsync(scope: initialScope, key: initialKey)
    }

    private func hydratePersistedTreeAsync(scope: ScanScope, key: String) {
        let cache = self.cacheService
        Task.detached(priority: .userInitiated) { [weak viewModel = self] in
            let loadedTree = cache.loadCachedDiskTree(scope: key)
            let loadedLarge = cache.loadCachedLargeFiles(minBytes: 500 * 1024 * 1024, scope: key)
            await MainActor.run {
                guard let viewModel else { return }
                if let loadedLarge, viewModel.cachedLargeFiles[key] == nil {
                    viewModel.cachedLargeFiles[key] = loadedLarge.files
                }
                if let loadedTree {
                    var merged = loadedTree.tree.nodeIndex
                    if let existing = viewModel.nodeIndexByCacheKey[key] {
                        for (k, v) in existing {
                            merged[k] = v
                        }
                    }
                    viewModel.nodeIndexByCacheKey[key] = merged
                    if viewModel.cachedRoots[key] == nil {
                        viewModel.cachedRoots[key] = loadedTree.tree.root
                        viewModel.cachedRootDates[key] = loadedTree.date
                        if viewModel.currentCacheKey == key && viewModel.currentRoot == nil {
                            viewModel.activeStack = DiskNavigationStack(root: loadedTree.tree.root)
                            viewModel.syncNavigationProperties()
                            viewModel.selectedItem = loadedTree.tree.root.children?.first
                            viewModel.lastCachedDate = loadedTree.date
                        }
                    }
                    // Only prewarm legacy root-only caches AFTER checking persisted disk_tree file
                    viewModel.prewarmIndexIfNeeded(scope: scope, key: key)
                }
            }
        }
    }

    private func syncNavigationProperties() {
        let stack = activeStack
        currentRoot = stack.current
        navigationHistory = stack.history
        recomputeDisplayedChildren()
    }

    private func recomputeDisplayedChildren() {
        guard let children = currentRoot?.children else {
            displayedChildren = []
            return
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            displayedChildren = children
        } else {
            displayedChildren = children.filter { $0.name.localizedCaseInsensitiveContains(query) }
        }
    }

    private func cancelActiveNavigation() {
        navigationGeneration &+= 1
        navigationTask?.cancel()
        navigationTask = nil
        scanCompletedCount = 0
        scanTotalCount = 0
    }

    private func persistTreeCache(for key: String) {
        guard let root = cachedRoots[key] else { return }
        var index = nodeIndexByCacheKey[key] ?? [:]
        if index.count > Self.maxPersistedNodes {
            // Keep shallowest paths first when enforcing disk cache size bound
            let kept = index
                .sorted { $0.key.count < $1.key.count }
                .prefix(Self.maxPersistedNodes)
            index = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
            nodeIndexByCacheKey[key] = index
        }
        let tree = DiskScanTreeResult(root: root, nodeIndex: index)
        cacheService.saveDiskTree(tree, scope: key)
    }

    /// Silently builds & persists multi-level `nodeIndex` for legacy root-only caches without disrupting the UI.
    private func prewarmIndexIfNeeded(scope: ScanScope, key: String) {
        let existingCount = nodeIndexByCacheKey[key]?.count ?? 0
        guard existingCount <= 1, cachedRoots[key] != nil else { return }
        guard prewarmTask == nil else { return }

        let targetURL = scope == .userHome ? FileManager.default.homeDirectoryForCurrentUser : URL(fileURLWithPath: "/")
        let targetHidden = showHiddenFiles
        let scanner = self.scannerService

        isPrewarmingCache = true
        prewarmTask = Task.detached(priority: .background) { [weak viewModel = self] in
            let scannedResult: DiskScanTreeResult? = try? await scanner.scanDirectoryTree(
                url: targetURL,
                includeHiddenFiles: targetHidden,
                maxCachedDepth: 4,
                maxIndexedNodes: Self.maxPersistedNodes
            )
            let wasCancelled = Task.isCancelled

            await MainActor.run {
                guard let viewModel else { return }
                viewModel.isPrewarmingCache = false
                viewModel.prewarmTask = nil
                guard !wasCancelled, let result = scannedResult else { return }

                var merged = viewModel.nodeIndexByCacheKey[key] ?? [:]
                for (k, v) in result.nodeIndex {
                    merged[k] = v
                }
                viewModel.nodeIndexByCacheKey[key] = merged
                viewModel.cachedRoots[key] = result.root
                let now = Date()
                viewModel.cachedRootDates[key] = now
                if viewModel.currentCacheKey == key {
                    viewModel.lastCachedDate = now
                    if viewModel.navigationHistory.isEmpty && !viewModel.isScanningHierarchy {
                        var stack = viewModel.activeStack
                        stack.replaceCurrent(with: result.root)
                        viewModel.activeStack = stack
                        viewModel.syncNavigationProperties()
                        viewModel.preserveOrSelectFirst(in: result.root)
                    }
                }
                viewModel.persistTreeCache(for: key)
            }
        }
    }

    @MainActor
    public func refreshStorageInfo() {
        let targetURL = scanScope == .userHome ? FileManager.default.homeDirectoryForCurrentUser : URL(fileURLWithPath: "/")
        self.diskStorageInfo = scannerService.getStorageInfo(for: targetURL)
    }

    @MainActor
    public func setScope(_ newScope: ScanScope) {
        guard newScope != scanScope else { return }
        cancelActiveNavigation()
        isScanningHierarchy = false

        prewarmTask?.cancel()
        prewarmTask = nil
        isPrewarmingCache = false

        largeFilesTask?.cancel()
        largeFilesTask = nil
        isScanningLargeFiles = false

        if let current = currentRoot, navigationHistory.isEmpty {
            cachedRoots[currentCacheKey] = current
        }
        selectedItems[scanScope] = selectedItem

        scanScope = newScope
        if navigationStacks[newScope]?.current == nil, let cached = cachedRoots[currentCacheKey] {
            navigationStacks[newScope] = DiskNavigationStack(root: cached)
        }
        syncNavigationProperties()
        selectedItem = selectedItems[newScope] ?? currentRoot?.children?.first
        lastCachedDate = cachedRootDates[currentCacheKey]
        refreshStorageInfo()
        if (nodeIndexByCacheKey[currentCacheKey]?.count ?? 0) <= 1 {
            hydratePersistedTreeAsync(scope: newScope, key: currentCacheKey)
        }
    }

    @MainActor
    public func scanHomeDirectory() async {
        await scan(scope: .userHome, force: false)
    }

    /// Smart Refresh: rescans ONLY the current folder if inside a subfolder, or full root if at root.
    @MainActor
    public func refreshCurrentDirectory() async {
        if navigationHistory.isEmpty || currentRoot == nil {
            await scan(force: true)
        } else if let current = currentRoot {
            await refreshDirectoryProgressively(
                url: current.url,
                key: currentCacheKey,
                scope: scanScope,
                isRootLevel: false
            )
        }
    }

    @MainActor
    public func scan(scope: ScanScope? = nil, force: Bool = false) async {
        if let s = scope, s != scanScope {
            setScope(s)
        }

        let key = currentCacheKey
        let targetScope = scanScope

        if !force {
            if let inMemory = cachedRoots[key] {
                var stack = activeStack
                if stack.current == nil {
                    stack.reset(root: inMemory)
                    activeStack = stack
                }
                syncNavigationProperties()
                selectedItem = selectedItems[targetScope] ?? currentRoot?.children?.first
                lastCachedDate = cachedRootDates[key]
                statusMessage = "Hoàn tất (từ bộ nhớ đệm)."
                prewarmIndexIfNeeded(scope: targetScope, key: key)
                return
            }
            if let diskCached = cacheService.loadCachedDiskTree(scope: key) {
                cachedRoots[key] = diskCached.tree.root
                cachedRootDates[key] = diskCached.date
                nodeIndexByCacheKey[key] = diskCached.tree.nodeIndex

                activeStack = DiskNavigationStack(root: diskCached.tree.root)
                syncNavigationProperties()
                selectedItem = diskCached.tree.root.children?.first
                lastCachedDate = diskCached.date
                statusMessage = "Hoàn tất (từ bộ nhớ đệm)."
                prewarmIndexIfNeeded(scope: targetScope, key: key)
                return
            }
        }

        prewarmTask?.cancel()
        prewarmTask = nil
        isPrewarmingCache = false

        cancelActiveNavigation()
        let gen = navigationGeneration

        isScanningHierarchy = true
        statusMessage = targetScope == .userHome ? "Đang phân tích thư mục người dùng..." : "Đang phân tích toàn bộ ổ đĩa hệ thống..."

        let targetURL = targetScope == .userHome ? FileManager.default.homeDirectoryForCurrentUser : URL(fileURLWithPath: "/")
        let targetHidden = showHiddenFiles
        refreshStorageInfo()

        if let quick = try? scannerService.scanDirectoryQuick(url: targetURL, includeHiddenFiles: targetHidden) {
            activeStack = DiskNavigationStack(root: quick)
            syncNavigationProperties()
            selectedItem = quick.children?.first
            scanCompletedCount = 0
            scanTotalCount = quick.children?.filter(\.isDirectory).count ?? 0
        }

        let scanner = self.scannerService
        let targetKey = targetURL.standardizedFileURL.path

        let task = Task.detached(priority: .userInitiated) { [weak viewModel = self] in
            do {
                let result = try await scanner.scanDirectoryProgressive(
                    url: targetURL,
                    includeHiddenFiles: targetHidden,
                    maxCachedDepth: 4,
                    maxIndexedNodes: Self.maxPersistedNodes,
                    onProgress: { progress in
                        Task { @MainActor in
                            guard let viewModel,
                                  viewModel.navigationGeneration == gen,
                                  viewModel.isScanningHierarchy,
                                  viewModel.scanScope == targetScope,
                                  viewModel.currentCacheKey == key,
                                  viewModel.currentRoot?.url.standardizedFileURL.path == targetKey else { return }
                            viewModel.scanCompletedCount = progress.completedCount
                            viewModel.scanTotalCount = progress.totalCount
                            var stack = viewModel.activeStack
                            stack.replaceCurrent(with: progress.snapshot)
                            viewModel.activeStack = stack
                            viewModel.syncNavigationProperties()
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let viewModel,
                          viewModel.navigationGeneration == gen,
                          viewModel.scanScope == targetScope,
                          viewModel.currentCacheKey == key else { return }
                    viewModel.cachedRoots[key] = result.root
                    viewModel.nodeIndexByCacheKey[key] = result.nodeIndex
                    let now = Date()
                    viewModel.lastCachedDate = now
                    viewModel.cachedRootDates[key] = now
                    viewModel.persistTreeCache(for: key)

                    if viewModel.currentRoot?.url.standardizedFileURL.path == targetKey || viewModel.currentRoot == nil {
                        var stack = viewModel.activeStack
                        if stack.current == nil {
                            stack.reset(root: result.root)
                        } else {
                            stack.replaceCurrent(with: result.root)
                        }
                        viewModel.activeStack = stack
                        viewModel.syncNavigationProperties()
                        viewModel.preserveOrSelectFirst(in: result.root)
                    }
                    viewModel.scanCompletedCount = 0
                    viewModel.scanTotalCount = 0
                    viewModel.statusMessage = "Hoàn tất."
                    viewModel.isScanningHierarchy = false
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let viewModel,
                          viewModel.navigationGeneration == gen,
                          viewModel.scanScope == targetScope else { return }
                    let msg = "Lỗi quét: \(error.localizedDescription)"
                    viewModel.statusMessage = msg
                    viewModel.errorMessage = msg
                    viewModel.showErrorAlert = true
                    viewModel.scanCompletedCount = 0
                    viewModel.scanTotalCount = 0
                    viewModel.isScanningHierarchy = false
                }
            }
        }
        navigationTask = task
        await task.value
    }

    @MainActor
    public func toggleHiddenFiles() async {
        showHiddenFiles.toggle()
        UserDefaults.standard.set(showHiddenFiles, forKey: Self.showHiddenFilesKey)

        cancelActiveNavigation()
        prewarmTask?.cancel()
        prewarmTask = nil
        isPrewarmingCache = false
        largeFilesTask?.cancel()
        largeFilesTask = nil
        isScanningLargeFiles = false

        guard let current = currentRoot else {
            await scan(force: true)
            return
        }

        let key = currentCacheKey
        let targetScope = scanScope
        let currentPath = current.url.standardizedFileURL.path

        if let indexed = nodeIndexByCacheKey[key]?[currentPath] {
            var stack = activeStack
            stack.replaceCurrent(with: indexed)
            activeStack = stack
            syncNavigationProperties()
            preserveOrSelectFirst(in: indexed)
            lastCachedDate = cachedRootDates[key]
            statusMessage = "Hoàn tất (từ bộ nhớ đệm)."
            isScanningHierarchy = false
            prewarmIndexIfNeeded(scope: targetScope, key: key)
            if filterMode != .hierarchy {
                await ensureLargeFilesScanned(force: false)
            }
            return
        }

        if navigationHistory.isEmpty {
            if let inMemory = cachedRoots[key] {
                activeStack = DiskNavigationStack(root: inMemory)
                syncNavigationProperties()
                preserveOrSelectFirst(in: inMemory)
                lastCachedDate = cachedRootDates[key]
                statusMessage = "Hoàn tất (từ bộ nhớ đệm)."
                isScanningHierarchy = false
                prewarmIndexIfNeeded(scope: targetScope, key: key)
                if filterMode != .hierarchy {
                    await ensureLargeFilesScanned(force: false)
                }
                return
            }
            if let diskCached = cacheService.loadCachedDiskTree(scope: key) {
                cachedRoots[key] = diskCached.tree.root
                cachedRootDates[key] = diskCached.date
                nodeIndexByCacheKey[key] = diskCached.tree.nodeIndex
                activeStack = DiskNavigationStack(root: diskCached.tree.root)
                syncNavigationProperties()
                preserveOrSelectFirst(in: diskCached.tree.root)
                lastCachedDate = diskCached.date
                statusMessage = "Hoàn tất (từ bộ nhớ đệm)."
                isScanningHierarchy = false
                prewarmIndexIfNeeded(scope: targetScope, key: key)
                if filterMode != .hierarchy {
                    await ensureLargeFilesScanned(force: false)
                }
                return
            }
        } else if !showHiddenFiles, let children = current.children {
            let filtered = children.filter { !$0.isHidden }
            let updated = DiskItem(
                id: current.id,
                url: current.url,
                name: current.name,
                isDirectory: current.isDirectory,
                size: current.size,
                children: filtered,
                isProtected: current.isProtected,
                modificationDate: current.modificationDate,
                isHidden: current.isHidden
            )
            var stack = activeStack
            stack.replaceCurrent(with: updated)
            activeStack = stack
            syncNavigationProperties()
            preserveOrSelectFirst(in: updated)
            statusMessage = "Hoàn tất."
            isScanningHierarchy = false
            if filterMode != .hierarchy {
                await ensureLargeFilesScanned(force: false)
            }
            return
        }

        await refreshDirectoryProgressively(url: current.url, key: key, scope: targetScope, isRootLevel: navigationHistory.isEmpty)

        if filterMode != .hierarchy {
            await ensureLargeFilesScanned(force: true)
        }
    }

    @MainActor
    public func ensureLargeFilesScanned(force: Bool = false) async {
        guard !isScanningLargeFiles else { return }

        let key = currentCacheKey
        let minBytes: Int64 = 500 * 1024 * 1024

        if !force, cachedLargeFiles[key] != nil {
            return
        }

        if !force, let diskCached = cacheService.loadCachedLargeFiles(minBytes: minBytes, scope: key) {
            cachedLargeFiles[key] = diskCached.files
            statusMessage = "Tìm thấy \(diskCached.files.count) tệp lớn (từ bộ nhớ đệm)."
            return
        }

        largeFilesTask?.cancel()
        isScanningLargeFiles = true
        statusMessage = "Đang tìm các tệp lớn..."
        let targetURL = scanScope == .userHome ? FileManager.default.homeDirectoryForCurrentUser : URL(fileURLWithPath: "/")
        let targetHidden = showHiddenFiles
        let scanner = self.scannerService
        let cache = self.cacheService

        let task = Task.detached(priority: .utility) { [weak viewModel = self] in
            let files = await scanner.findLargeFiles(at: targetURL, minSizeBytes: minBytes, includeHiddenFiles: targetHidden)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let viewModel, viewModel.currentCacheKey == key else { return }
                viewModel.cachedLargeFiles[key] = files
                cache.saveLargeFiles(files, minBytes: minBytes, scope: key)
                viewModel.statusMessage = "Tìm thấy \(files.count) tệp lớn."
                viewModel.isScanningLargeFiles = false
            }
        }
        largeFilesTask = task
        await task.value
    }

    @MainActor
    public func scanLargeFiles(minBytes: Int64 = 500 * 1024 * 1024, force: Bool = false) async {
        await ensureLargeFilesScanned(force: force)
    }

    @MainActor
    public func navigateInto(item: DiskItem) async {
        guard item.isDirectory else { return }
        let targetPath = item.url.standardizedFileURL.path

        if currentRoot?.url.standardizedFileURL.path == targetPath {
            return
        }

        cancelActiveNavigation()

        let key = currentCacheKey
        let targetScope = scanScope

        // 1. Instant 0ms navigation from persistent/in-memory tree index!
        if let cachedNode = nodeIndexByCacheKey[key]?[targetPath], cachedNode.children != nil {
            var stack = activeStack
            stack.push(cachedNode)
            activeStack = stack
            syncNavigationProperties()
            selectedItem = cachedNode.children?.first
            selectedItems[targetScope] = selectedItem
            isScanningHierarchy = false
            statusMessage = "Hoàn tất (từ bộ nhớ đệm)."
            return
        }

        // 2. Cache miss -> Instant 0ms stable listing + non-jumping progressive sizing + persist to disk cache
        do {
            let quickRoot = try scannerService.scanDirectoryQuick(url: item.url, includeHiddenFiles: showHiddenFiles)
            var stack = activeStack
            stack.push(quickRoot)
            activeStack = stack
            syncNavigationProperties()
            selectedItem = quickRoot.children?.first
            selectedItems[targetScope] = selectedItem
            scanCompletedCount = 0
            scanTotalCount = quickRoot.children?.filter(\.isDirectory).count ?? 0
        } catch {
            let msg = "Không thể mở thư mục: \(error.localizedDescription)"
            statusMessage = msg
            errorMessage = msg
            showErrorAlert = true
            isScanningHierarchy = false
            return
        }

        await refreshDirectoryProgressively(url: item.url, key: key, scope: targetScope, isRootLevel: false)
    }

    @MainActor
    public func navigateBack() async {
        cancelActiveNavigation()
        isScanningHierarchy = false

        var stack = activeStack
        guard let previous = stack.goBack() else { return }
        let key = currentCacheKey
        let targetScope = scanScope
        let prevPath = previous.url.standardizedFileURL.path

        if let indexed = nodeIndexByCacheKey[key]?[prevPath], indexed.children != nil {
            stack.replaceCurrent(with: indexed)
        } else if stack.history.isEmpty, let cachedRoot = cachedRoots[key] {
            stack.replaceCurrent(with: cachedRoot)
        }

        activeStack = stack
        syncNavigationProperties()
        selectedItem = currentRoot?.children?.first
        selectedItems[targetScope] = selectedItem

        if currentRoot?.children == nil {
            await refreshDirectoryProgressively(url: previous.url, key: key, scope: targetScope, isRootLevel: stack.history.isEmpty)
        }
    }

    @MainActor
    public func navigateToBreadcrumb(_ item: DiskItem) async {
        let targetPath = item.url.standardizedFileURL.path
        guard currentRoot?.url.standardizedFileURL.path != targetPath else { return }

        cancelActiveNavigation()
        isScanningHierarchy = false

        var stack = activeStack
        guard let jumped = stack.jumpTo(url: item.url) else { return }
        let key = currentCacheKey
        let targetScope = scanScope

        if let indexed = nodeIndexByCacheKey[key]?[targetPath], indexed.children != nil {
            stack.replaceCurrent(with: indexed)
        } else if stack.history.isEmpty, let cachedRoot = cachedRoots[key] {
            stack.replaceCurrent(with: cachedRoot)
        }

        activeStack = stack
        syncNavigationProperties()
        selectedItem = currentRoot?.children?.first
        selectedItems[targetScope] = selectedItem

        if currentRoot?.children == nil {
            await refreshDirectoryProgressively(url: jumped.url, key: key, scope: targetScope, isRootLevel: stack.history.isEmpty)
        }
    }

    @MainActor
    private func refreshDirectoryProgressively(url: URL, key: String, scope: ScanScope, isRootLevel: Bool) async {
        // Pause any background warmup so user-initiated folder scan gets 100% disk I/O bandwidth
        prewarmTask?.cancel()
        prewarmTask = nil
        isPrewarmingCache = false

        cancelActiveNavigation()
        let gen = navigationGeneration
        isScanningHierarchy = true
        statusMessage = "Đang tính dung lượng thư mục '\(url.lastPathComponent)'..."

        let targetHidden = showHiddenFiles
        let targetPath = url.standardizedFileURL.path
        let scanner = self.scannerService

        let task = Task.detached(priority: .userInitiated) { [weak viewModel = self] in
            do {
                let result = try await scanner.scanDirectoryProgressive(
                    url: url,
                    includeHiddenFiles: targetHidden,
                    maxCachedDepth: 4,
                    maxIndexedNodes: Self.maxPersistedNodes,
                    onProgress: { progress in
                        Task { @MainActor in
                            guard let viewModel,
                                  viewModel.navigationGeneration == gen,
                                  viewModel.isScanningHierarchy,
                                  viewModel.scanScope == scope,
                                  viewModel.currentCacheKey == key,
                                  viewModel.currentRoot?.url.standardizedFileURL.path == targetPath else { return }
                            viewModel.scanCompletedCount = progress.completedCount
                            viewModel.scanTotalCount = progress.totalCount
                            var stack = viewModel.activeStack
                            stack.replaceCurrent(with: progress.snapshot)
                            viewModel.activeStack = stack
                            viewModel.syncNavigationProperties()
                        }
                    }
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let viewModel,
                          viewModel.navigationGeneration == gen,
                          viewModel.scanScope == scope,
                          viewModel.currentCacheKey == key else { return }
                    var index = viewModel.nodeIndexByCacheKey[key] ?? [:]
                    for (k, v) in result.nodeIndex {
                        index[k] = v
                    }
                    viewModel.nodeIndexByCacheKey[key] = index

                    if isRootLevel {
                        viewModel.cachedRoots[key] = result.root
                        let now = Date()
                        viewModel.lastCachedDate = now
                        viewModel.cachedRootDates[key] = now
                    }
                    // Always persist newly scanned subtree into on-disk tree cache so future clicks are 0ms!
                    viewModel.persistTreeCache(for: key)

                    if viewModel.currentRoot?.url.standardizedFileURL.path == targetPath {
                        var stack = viewModel.activeStack
                        stack.replaceCurrent(with: result.root)
                        viewModel.activeStack = stack
                        viewModel.syncNavigationProperties()
                        viewModel.preserveOrSelectFirst(in: result.root)
                    }
                    viewModel.scanCompletedCount = 0
                    viewModel.scanTotalCount = 0
                    viewModel.statusMessage = "Hoàn tất."
                    viewModel.isScanningHierarchy = false
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let viewModel,
                          viewModel.navigationGeneration == gen,
                          viewModel.scanScope == scope else { return }
                    let msg = "Không thể mở thư mục: \(error.localizedDescription)"
                    viewModel.statusMessage = msg
                    viewModel.errorMessage = msg
                    viewModel.showErrorAlert = true
                    viewModel.scanCompletedCount = 0
                    viewModel.scanTotalCount = 0
                    viewModel.isScanningHierarchy = false
                }
            }
        }
        navigationTask = task
        await task.value
    }

    @MainActor
    private func preserveOrSelectFirst(in root: DiskItem) {
        if let currentSelected = selectedItem,
           let match = root.children?.first(where: { $0.url.standardizedFileURL.path == currentSelected.url.standardizedFileURL.path }) {
            selectedItem = match
        } else {
            selectedItem = root.children?.first
        }
        selectedItems[scanScope] = selectedItem
    }

    @MainActor
    public func trashItem(_ item: DiskItem) async {
        do {
            try trashService.trashItem(at: item.url)
            let key = currentCacheKey
            let trashedPath = item.url.standardizedFileURL.path

            // Evict trashed path, its descendants, and stale ancestor entries from node index
            let ancestorPaths = Set(navigationHistory.map { $0.url.standardizedFileURL.path })
            if var index = nodeIndexByCacheKey[key] {
                index = index.filter { path, _ in
                    path != trashedPath
                        && !path.hasPrefix(trashedPath + "/")
                        && !ancestorPaths.contains(path)
                }
                nodeIndexByCacheKey[key] = index
            }

            if let root = currentRoot {
                let result = try await scannerService.scanDirectoryTree(
                    url: root.url,
                    includeHiddenFiles: showHiddenFiles,
                    maxCachedDepth: 2
                )
                var index = nodeIndexByCacheKey[key] ?? [:]
                for (k, v) in result.nodeIndex {
                    index[k] = v
                }
                nodeIndexByCacheKey[key] = index

                var stack = activeStack
                stack.replaceCurrent(with: result.root)
                activeStack = stack
                syncNavigationProperties()
                preserveOrSelectFirst(in: result.root)

                if navigationHistory.isEmpty {
                    cachedRoots[key] = result.root
                    let now = Date()
                    lastCachedDate = now
                    cachedRootDates[key] = now
                }
                persistTreeCache(for: key)
            }
            if var scopeFiles = cachedLargeFiles[key] {
                scopeFiles.removeAll { $0.url.standardizedFileURL.path == trashedPath || $0.id == item.id }
                cachedLargeFiles[key] = scopeFiles
                cacheService.saveLargeFiles(scopeFiles, minBytes: 500 * 1024 * 1024, scope: key)
            }
            refreshStorageInfo()
        } catch {
            let msg = "Không thể xoá tệp: \(error.localizedDescription)"
            statusMessage = msg
            errorMessage = msg
            showErrorAlert = true
        }
    }
}
