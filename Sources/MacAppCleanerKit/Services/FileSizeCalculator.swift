import Foundation

public enum FileSizeMetric: Sendable {
    case allocated
    case logical
}

public enum FileSizeCalculator {
    private static let resourceKeys: Set<URLResourceKey> = [
        .isSymbolicLinkKey,
        .isDirectoryKey,
        .isRegularFileKey,
        .totalFileAllocatedSizeKey,
        .fileSizeKey
    ]

    public static func size(
        of url: URL,
        metric: FileSizeMetric = .allocated,
        skipHiddenFiles: Bool = false,
        skipPaths: Set<String> = []
    ) -> Int64 {
        guard let rootValues = try? url.resourceValues(forKeys: resourceKeys) else {
            return 0
        }

        if rootValues.isSymbolicLink == true {
            return 0
        }

        if rootValues.isDirectory != true {
            guard rootValues.isRegularFile == true else { return 0 }
            return byteCount(from: rootValues, metric: metric)
        }

        let options: FileManager.DirectoryEnumerationOptions = skipHiddenFiles ? [.skipsHiddenFiles] : []
        // Never pass .skipsPackageDescendants so .app, .framework, and plugin bundles are measured accurately.
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: Array(resourceKeys),
            options: options
        ) else {
            return 0
        }

        var normalizedSkipPaths: Set<String> = []
        if !skipPaths.isEmpty {
            for rawPath in skipPaths {
                let skipURL = URL(fileURLWithPath: rawPath)
                normalizedSkipPaths.insert(skipURL.standardized.path)
                normalizedSkipPaths.insert(Self.parentResolvedPath(for: skipURL))
            }
        }

        var total: Int64 = 0
        while let fileURL = enumerator.nextObject() as? URL {
            if Task.isCancelled { break }

            if !normalizedSkipPaths.isEmpty {
                let std = fileURL.standardized.path
                let parentResolved = Self.parentResolvedPath(for: fileURL)
                if normalizedSkipPaths.contains(std) || normalizedSkipPaths.contains(parentResolved) {
                    enumerator.skipDescendants()
                    continue
                }
            }

            guard let values = try? fileURL.resourceValues(forKeys: resourceKeys) else {
                continue
            }

            if values.isSymbolicLink == true {
                if values.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            if values.isRegularFile == true {
                total += byteCount(from: values, metric: metric)
            }
        }

        return total
    }

    private static func parentResolvedPath(for url: URL) -> String {
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        return parent.appendingPathComponent(url.lastPathComponent).standardized.path
    }

    private static func byteCount(from values: URLResourceValues, metric: FileSizeMetric) -> Int64 {
        switch metric {
        case .allocated:
            return Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        case .logical:
            return Int64(values.fileSize ?? 0)
        }
    }
}
