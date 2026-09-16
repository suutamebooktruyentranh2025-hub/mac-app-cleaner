import Foundation

public struct DiskScanTreeResult: Sendable, Codable {
    public let root: DiskItem
    public let nodeIndex: [String: DiskItem]

    public init(root: DiskItem, nodeIndex: [String: DiskItem]) {
        self.root = root
        self.nodeIndex = nodeIndex
    }
}

public struct DiskScanProgress: Sendable {
    public let snapshot: DiskItem
    public let completedCount: Int
    public let totalCount: Int

    public var fraction: Double {
        guard totalCount > 0 else { return 1.0 }
        return min(1.0, max(0.0, Double(completedCount) / Double(totalCount)))
    }

    public init(snapshot: DiskItem, completedCount: Int, totalCount: Int) {
        self.snapshot = snapshot
        self.completedCount = completedCount
        self.totalCount = totalCount
    }
}

public final class DiskScannerService: Sendable {
    public static let shared = DiskScannerService()
    private let safetyGuard: SafetyGuardService

    private static let nonTraversableSystemPaths: Set<String> = [
        "/System/Volumes/Data",
        "/Volumes",
        "/dev",
        "/System/Volumes/VM",
        "/System/Volumes/Preboot",
        "/System/Volumes/Update"
    ]

    private static let itemKeys: [URLResourceKey] = [
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .isPackageKey,
        .totalFileAllocatedSizeKey,
        .fileSizeKey,
        .contentModificationDateKey,
        .isHiddenKey
    ]

    public init(safetyGuard: SafetyGuardService = .shared) {
        self.safetyGuard = safetyGuard
    }

    public func getStorageInfo(for url: URL = URL(fileURLWithPath: "/")) -> DiskStorageInfo {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]

        var volumeName = "Ổ đĩa Macintosh"
        var totalCapacity: Int64 = 0
        var availableCapacity: Int64 = 0

        if let values = try? url.resourceValues(forKeys: keys) {
            if let name = values.volumeName, !name.isEmpty {
                volumeName = name
            }
            if let total = values.volumeTotalCapacity {
                totalCapacity = Int64(total)
            }
            if let availableImportant = values.volumeAvailableCapacityForImportantUsage {
                availableCapacity = availableImportant
            } else if let available = values.volumeAvailableCapacity {
                availableCapacity = Int64(available)
            }
        }

        // Fallback to FileManager filesystem attributes if needed
        if totalCapacity <= 0 {
            if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: url.path) {
                if let size = attrs[.systemSize] as? NSNumber {
                    totalCapacity = size.int64Value
                }
                if let free = attrs[.systemFreeSize] as? NSNumber, availableCapacity <= 0 {
                    availableCapacity = free.int64Value
                }
            }
        }

        return DiskStorageInfo(
            volumeName: volumeName,
            totalCapacity: totalCapacity,
            availableCapacity: availableCapacity,
            volumeURL: url
        )
    }

    /// Instant shallow directory listing (<5ms): immediate files have real sizes, subdirectories are flagged `isCalculatingSize = true`.
    public func scanDirectoryQuick(url: URL, includeHiddenFiles: Bool = false) throws -> DiskItem {
        let fileManager = FileManager.default
        let keySet = Set(Self.itemKeys)

        guard fileManager.fileExists(atPath: url.path) else {
            throw CocoaError(.fileNoSuchFile)
        }

        let rootValues = try? url.resourceValues(forKeys: keySet)
        let isProtected = safetyGuard.isSystemProtected(url: url)
        let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        let modDate = rootValues?.contentModificationDate

        if rootValues?.isSymbolicLink == true {
            return DiskItem(url: url, name: name, isDirectory: false, size: 0, isProtected: isProtected, modificationDate: modDate)
        }

        if rootValues?.isDirectory != true {
            let size = Int64(rootValues?.totalFileAllocatedSize ?? rootValues?.fileSize ?? 0)
            return DiskItem(url: url, name: name, isDirectory: false, size: size, isProtected: isProtected, modificationDate: modDate)
        }

        let options: FileManager.DirectoryEnumerationOptions = includeHiddenFiles ? [] : [.skipsHiddenFiles]
        let contents = (try? fileManager.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: Self.itemKeys,
            options: options
        )) ?? []

        var files: [DiskItem] = []
        var dirs: [DiskItem] = []
        var totalImmediateSize: Int64 = 0

        for childURL in contents {
            guard let values = try? childURL.resourceValues(forKeys: keySet) else { continue }
            let childProtected = safetyGuard.isSystemProtected(url: childURL)
            let childModDate = values.contentModificationDate
            let isHidden = childURL.lastPathComponent.hasPrefix(".") || (values.isHidden ?? false)

            if values.isSymbolicLink == true {
                files.append(DiskItem(
                    url: childURL,
                    name: childURL.lastPathComponent,
                    isDirectory: false,
                    size: 0,
                    children: nil,
                    isProtected: childProtected,
                    modificationDate: childModDate,
                    isHidden: isHidden,
                    isCalculatingSize: false
                ))
            } else if values.isDirectory == true {
                dirs.append(DiskItem(
                    url: childURL,
                    name: childURL.lastPathComponent,
                    isDirectory: true,
                    size: 0,
                    children: nil,
                    isProtected: childProtected,
                    modificationDate: childModDate,
                    isHidden: isHidden,
                    isCalculatingSize: true
                ))
            } else {
                let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                totalImmediateSize += size
                files.append(DiskItem(
                    url: childURL,
                    name: childURL.lastPathComponent,
                    isDirectory: false,
                    size: size,
                    children: nil,
                    isProtected: childProtected,
                    modificationDate: childModDate,
                    isHidden: isHidden,
                    isCalculatingSize: false
                ))
            }
        }

        files.sort { $0.size > $1.size }
        dirs.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let combined = dirs + files

        return DiskItem(
            url: url,
            name: name,
            isDirectory: true,
            size: totalImmediateSize,
            children: combined,
            isProtected: isProtected,
            modificationDate: modDate,
            isCalculatingSize: !dirs.isEmpty
        )
    }

    public func scanDirectory(url: URL, maxDepth: Int = 1, includeHiddenFiles: Bool = false) async throws -> DiskItem {
        let result = try await scanDirectoryTree(
            url: url,
            includeHiddenFiles: includeHiddenFiles,
            maxCachedDepth: max(1, maxDepth)
        )
        return result.root
    }

    /// Single-pass directory scan that builds a multi-level in-memory node index for instant 0ms drill-down.
    public func scanDirectoryTree(
        url: URL,
        includeHiddenFiles: Bool = false,
        maxCachedDepth: Int = 4,
        maxIndexedNodes: Int = 6_000
    ) async throws -> DiskScanTreeResult {
        try await scanDirectoryProgressive(
            url: url,
            includeHiddenFiles: includeHiddenFiles,
            maxCachedDepth: maxCachedDepth,
            maxIndexedNodes: maxIndexedNodes,
            onPartialUpdate: nil,
            onProgress: nil
        )
    }

    /// Streams throttled, order-stable partial snapshots while computing a multi-level `DiskScanTreeResult` concurrently.
    /// Row order stays fixed during calculation (zero row jumping) and sorts descending by size once upon completion.
    public func scanDirectoryProgressive(
        url: URL,
        includeHiddenFiles: Bool = false,
        maxCachedDepth: Int = 4,
        maxIndexedNodes: Int = 6_000,
        onPartialUpdate: (@Sendable (DiskItem) -> Void)? = nil,
        onProgress: (@Sendable (DiskScanProgress) -> Void)? = nil
    ) async throws -> DiskScanTreeResult {
        let fileManager = FileManager.default
        let keySet = Set(Self.itemKeys)

        guard fileManager.fileExists(atPath: url.path) else {
            throw CocoaError(.fileNoSuchFile)
        }

        let rootValues = try? url.resourceValues(forKeys: keySet)
        let isProtected = safetyGuard.isSystemProtected(url: url)
        let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
        let modDate = rootValues?.contentModificationDate
        let rootKey = url.standardizedFileURL.path

        if rootValues?.isSymbolicLink == true {
            let item = DiskItem(url: url, name: name, isDirectory: false, size: 0, isProtected: isProtected, modificationDate: modDate)
            return DiskScanTreeResult(root: item, nodeIndex: [rootKey: item])
        }

        if rootValues?.isDirectory != true {
            let size = Int64(rootValues?.totalFileAllocatedSize ?? rootValues?.fileSize ?? 0)
            let item = DiskItem(url: url, name: name, isDirectory: false, size: size, isProtected: isProtected, modificationDate: modDate)
            return DiskScanTreeResult(root: item, nodeIndex: [rootKey: item])
        }

        let options: FileManager.DirectoryEnumerationOptions = includeHiddenFiles ? [] : [.skipsHiddenFiles]
        let contents = (try? fileManager.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: Self.itemKeys,
            options: options
        )) ?? []

        struct DirMeta: Sendable {
            let id: UUID
            let url: URL
            let isProtected: Bool
            let modDate: Date?
            let isHidden: Bool
            let isPackage: Bool
        }

        var fileItems: [DiskItem] = []
        var dirMetas: [DirMeta] = []

        for childURL in contents {
            if Task.isCancelled { break }
            guard let values = try? childURL.resourceValues(forKeys: keySet) else { continue }

            let childProtected = safetyGuard.isSystemProtected(url: childURL)
            let childModDate = values.contentModificationDate
            let isHidden = childURL.lastPathComponent.hasPrefix(".") || (values.isHidden ?? false)

            if values.isSymbolicLink == true {
                fileItems.append(DiskItem(
                    url: childURL,
                    name: childURL.lastPathComponent,
                    isDirectory: false,
                    size: 0,
                    children: nil,
                    isProtected: childProtected,
                    modificationDate: childModDate,
                    isHidden: isHidden
                ))
            } else if values.isDirectory == true {
                dirMetas.append(DirMeta(
                    id: UUID(),
                    url: childURL,
                    isProtected: childProtected,
                    modDate: childModDate,
                    isHidden: isHidden,
                    isPackage: values.isPackage ?? false
                ))
            } else {
                let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                fileItems.append(DiskItem(
                    url: childURL,
                    name: childURL.lastPathComponent,
                    isDirectory: false,
                    size: size,
                    children: nil,
                    isProtected: childProtected,
                    modificationDate: childModDate,
                    isHidden: isHidden
                ))
            }
        }

        // Fixed stable order matching scanDirectoryQuick so rows NEVER jump while sizes calculate
        dirMetas.sort { $0.url.lastPathComponent.localizedCaseInsensitiveCompare($1.url.lastPathComponent) == .orderedAscending }
        fileItems.sort { $0.size > $1.size }
        let orderedDirIDs = dirMetas.map(\.id)

        var resolvedDirItems: [UUID: DiskItem] = [:]
        for meta in dirMetas {
            resolvedDirItems[meta.id] = DiskItem(
                id: meta.id,
                url: meta.url,
                name: meta.url.lastPathComponent,
                isDirectory: true,
                size: 0,
                children: nil,
                isProtected: meta.isProtected,
                modificationDate: meta.modDate,
                isHidden: meta.isHidden,
                isCalculatingSize: true
            )
        }

        func buildSnapshot(stillCalculating: Bool) -> DiskItem {
            var allChildren: [DiskItem]
            if stillCalculating {
                // Stable order in-place: update resolved sizes without reshuffling rows
                allChildren = orderedDirIDs.compactMap { resolvedDirItems[$0] } + fileItems
            } else {
                allChildren = Array(resolvedDirItems.values) + fileItems
                allChildren.sort { lhs, rhs in
                    if lhs.size != rhs.size {
                        return lhs.size > rhs.size
                    }
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                }
            }
            let total = allChildren.reduce(Int64(0)) { $0 + $1.size }
            return DiskItem(
                url: url,
                name: name,
                isDirectory: true,
                size: total,
                children: allChildren,
                isProtected: isProtected,
                modificationDate: modDate,
                isCalculatingSize: stillCalculating
            )
        }

        func emit(snapshot: DiskItem, completed: Int) {
            onPartialUpdate?(snapshot)
            onProgress?(DiskScanProgress(snapshot: snapshot, completedCount: completed, totalCount: dirMetas.count))
        }

        if (onPartialUpdate != nil || onProgress != nil), !dirMetas.isEmpty {
            emit(snapshot: buildSnapshot(stillCalculating: true), completed: 0)
        }

        let maxConcurrent = max(2, min(ProcessInfo.processInfo.activeProcessorCount, 8))
        let skipPaths = Self.nonTraversableSystemPaths
        let perBranchBudget = max(1, maxIndexedNodes / max(1, dirMetas.count))

        struct SubtreeOutput: Sendable {
            let id: UUID
            let item: DiskItem
            let nodes: [String: DiskItem]
        }

        var nodeIndex: [String: DiskItem] = [:]
        var completedDirs = 0
        var lastEmitTime = ContinuousClock.now
        let emitInterval: Duration = .milliseconds(150)

        await withTaskGroup(of: SubtreeOutput.self) { group in
            var nextIndex = 0

            func enqueue(_ meta: DirMeta) {
                group.addTask {
                    if Task.isCancelled || skipPaths.contains(meta.url.standardized.path) {
                        let empty = DiskItem(
                            id: meta.id,
                            url: meta.url,
                            name: meta.url.lastPathComponent,
                            isDirectory: true,
                            size: 0,
                            children: nil,
                            isProtected: meta.isProtected,
                            modificationDate: meta.modDate,
                            isHidden: meta.isHidden,
                            isCalculatingSize: false
                        )
                        return SubtreeOutput(id: meta.id, item: empty, nodes: [:])
                    }

                    if meta.isPackage || maxCachedDepth <= 1 {
                        let s = FileSizeCalculator.size(
                            of: meta.url,
                            metric: .allocated,
                            skipHiddenFiles: false,
                            skipPaths: skipPaths
                        )
                        let item = DiskItem(
                            id: meta.id,
                            url: meta.url,
                            name: meta.url.lastPathComponent,
                            isDirectory: true,
                            size: s,
                            children: nil,
                            isProtected: meta.isProtected,
                            modificationDate: meta.modDate,
                            isHidden: meta.isHidden,
                            isCalculatingSize: false
                        )
                        return SubtreeOutput(id: meta.id, item: item, nodes: [:])
                    }

                    var localIndex: [String: DiskItem] = [:]
                    let size = self.scanSubtree(
                        at: meta.url,
                        id: meta.id,
                        currentDepth: 1,
                        maxCachedDepth: maxCachedDepth,
                        includeHiddenFiles: includeHiddenFiles,
                        skipPaths: skipPaths,
                        budget: perBranchBudget,
                        nodeIndex: &localIndex
                    )
                    let item = DiskItem(
                        id: meta.id,
                        url: meta.url,
                        name: meta.url.lastPathComponent,
                        isDirectory: true,
                        size: size,
                        children: nil,
                        isProtected: meta.isProtected,
                        modificationDate: meta.modDate,
                        isHidden: meta.isHidden,
                        isCalculatingSize: false
                    )
                    return SubtreeOutput(id: meta.id, item: item, nodes: localIndex)
                }
            }

            let initialCount = min(maxConcurrent, dirMetas.count)
            while nextIndex < initialCount {
                enqueue(dirMetas[nextIndex])
                nextIndex += 1
            }

            for await output in group {
                resolvedDirItems[output.id] = output.item
                completedDirs += 1
                if nodeIndex.count < maxIndexedNodes {
                    for (k, v) in output.nodes where nodeIndex.count < maxIndexedNodes {
                        nodeIndex[k] = v
                    }
                }

                if nextIndex < dirMetas.count && !Task.isCancelled {
                    enqueue(dirMetas[nextIndex])
                    nextIndex += 1
                }

                if (onPartialUpdate != nil || onProgress != nil), !Task.isCancelled {
                    let now = ContinuousClock.now
                    if now - lastEmitTime >= emitInterval {
                        lastEmitTime = now
                        emit(snapshot: buildSnapshot(stillCalculating: true), completed: completedDirs)
                    }
                }
            }
        }

        let finalRoot = buildSnapshot(stillCalculating: false)
        guard !Task.isCancelled else {
            return DiskScanTreeResult(root: finalRoot, nodeIndex: [:])
        }
        nodeIndex[rootKey] = finalRoot
        if onPartialUpdate != nil || onProgress != nil {
            emit(snapshot: finalRoot, completed: dirMetas.count)
        }
        return DiskScanTreeResult(root: finalRoot, nodeIndex: nodeIndex)
    }

    /// Recursively scans a subdirectory in a single pass, computing true APFS size (including hidden files)
    /// while populating `nodeIndex` for instant drill-down up to `maxCachedDepth`.
    private func scanSubtree(
        at url: URL,
        id: UUID = UUID(),
        currentDepth: Int,
        maxCachedDepth: Int,
        includeHiddenFiles: Bool,
        skipPaths: Set<String>,
        budget: Int,
        nodeIndex: inout [String: DiskItem]
    ) -> Int64 {
        if Task.isCancelled || skipPaths.contains(url.standardized.path) {
            return 0
        }

        if currentDepth >= maxCachedDepth || nodeIndex.count >= budget {
            return FileSizeCalculator.size(
                of: url,
                metric: .allocated,
                skipHiddenFiles: false,
                skipPaths: skipPaths
            )
        }

        let fileManager = FileManager.default
        let keySet = Set(Self.itemKeys)

        // Enumerate ALL entries so directory total size stays accurate even when hidden children are omitted from UI list.
        guard let contents = try? fileManager.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: Self.itemKeys,
            options: []
        ) else {
            return 0
        }

        var visibleChildren: [DiskItem] = []
        var totalSize: Int64 = 0

        for childURL in contents {
            if Task.isCancelled { break }
            guard let values = try? childURL.resourceValues(forKeys: keySet) else { continue }

            let isHidden = childURL.lastPathComponent.hasPrefix(".") || (values.isHidden ?? false)
            let isVisible = includeHiddenFiles || !isHidden
            let childModDate = values.contentModificationDate
            let childProtected = isVisible ? safetyGuard.isSystemProtected(url: childURL) : false

            if values.isSymbolicLink == true {
                if isVisible {
                    visibleChildren.append(DiskItem(
                        url: childURL,
                        name: childURL.lastPathComponent,
                        isDirectory: false,
                        size: 0,
                        children: nil,
                        isProtected: childProtected,
                        modificationDate: childModDate,
                        isHidden: isHidden
                    ))
                }
                continue
            }

            if values.isDirectory == true {
                let childSize: Int64
                if values.isPackage == true || skipPaths.contains(childURL.standardized.path) {
                    childSize = skipPaths.contains(childURL.standardized.path)
                        ? 0
                        : FileSizeCalculator.size(
                            of: childURL,
                            metric: .allocated,
                            skipHiddenFiles: false,
                            skipPaths: skipPaths
                        )
                } else if isVisible {
                    childSize = scanSubtree(
                        at: childURL,
                        currentDepth: currentDepth + 1,
                        maxCachedDepth: maxCachedDepth,
                        includeHiddenFiles: includeHiddenFiles,
                        skipPaths: skipPaths,
                        budget: budget,
                        nodeIndex: &nodeIndex
                    )
                } else {
                    // Hidden folder excluded from UI children: measure size fast without indexing its children
                    childSize = FileSizeCalculator.size(
                        of: childURL,
                        metric: .allocated,
                        skipHiddenFiles: false,
                        skipPaths: skipPaths
                    )
                }

                totalSize += childSize
                if isVisible {
                    visibleChildren.append(DiskItem(
                        url: childURL,
                        name: childURL.lastPathComponent,
                        isDirectory: true,
                        size: childSize,
                        children: nil,
                        isProtected: childProtected,
                        modificationDate: childModDate,
                        isHidden: isHidden
                    ))
                }
            } else {
                let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                totalSize += size
                if isVisible {
                    visibleChildren.append(DiskItem(
                        url: childURL,
                        name: childURL.lastPathComponent,
                        isDirectory: false,
                        size: size,
                        children: nil,
                        isProtected: childProtected,
                        modificationDate: childModDate,
                        isHidden: isHidden
                    ))
                }
            }
        }

        if Task.isCancelled { return 0 }

        visibleChildren.sort { $0.size > $1.size }
        if nodeIndex.count < budget {
            let rootValues = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isHiddenKey])
            let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent
            let isHidden = url.lastPathComponent.hasPrefix(".") || (rootValues?.isHidden ?? false)
            let node = DiskItem(
                id: id,
                url: url,
                name: name,
                isDirectory: true,
                size: totalSize,
                children: visibleChildren,
                isProtected: safetyGuard.isSystemProtected(url: url),
                modificationDate: rootValues?.contentModificationDate,
                isHidden: isHidden
            )
            nodeIndex[url.standardizedFileURL.path] = node
        }

        return totalSize
    }

    public func findLargeFiles(at rootURL: URL, minSizeBytes: Int64, includeHiddenFiles: Bool = true) async -> [DiskItem] {
        if Task.isCancelled { return [] }

        let fileManager = FileManager.default
        let keys: [URLResourceKey] = [
            .totalFileAllocatedSizeKey,
            .fileSizeKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .isRegularFileKey,
            .contentModificationDateKey
        ]
        let options: FileManager.DirectoryEnumerationOptions = includeHiddenFiles
            ? [.skipsPackageDescendants]
            : [.skipsPackageDescendants, .skipsHiddenFiles]
        guard let enumerator = fileManager.enumerator(
            at: rootURL,
            includingPropertiesForKeys: keys,
            options: options
        ) else {
            return []
        }

        var results: [DiskItem] = []

        while let fileURL = enumerator.nextObject() as? URL {
            if Task.isCancelled { return [] }

            if Self.nonTraversableSystemPaths.contains(fileURL.standardized.path) {
                enumerator.skipDescendants()
                continue
            }

            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)) else {
                continue
            }

            if values.isSymbolicLink == true {
                if values.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            guard values.isRegularFile == true else { continue }

            let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
            if size >= minSizeBytes {
                let isProtected = safetyGuard.isSystemProtected(url: fileURL)
                results.append(DiskItem(
                    url: fileURL,
                    name: fileURL.lastPathComponent,
                    isDirectory: false,
                    size: size,
                    isProtected: isProtected,
                    modificationDate: values.contentModificationDate
                ))
            }
        }

        return results.sorted { $0.size > $1.size }
    }
}
