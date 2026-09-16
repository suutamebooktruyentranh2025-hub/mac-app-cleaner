import Foundation

/// Value-type directory navigation stack guaranteeing strictly unique canonical paths across breadcrumbs.
public struct DiskNavigationStack: Sendable {
    public private(set) var history: [DiskItem]
    public private(set) var current: DiskItem?

    public init(root: DiskItem? = nil) {
        self.history = []
        self.current = root
    }

    public var breadcrumbs: [DiskItem] {
        var result = history
        if let current {
            let currentPath = Self.canonicalPath(current.url)
            if result.last.map({ Self.canonicalPath($0.url) }) != currentPath {
                result.append(current)
            }
        }
        return result
    }

    public mutating func reset(root: DiskItem?) {
        history = []
        current = root
    }

    /// Navigates into `target`. Never produces duplicate breadcrumbs:
    /// - No-op if `target` is already the current folder.
    /// - Truncates back if `target` already exists in `history`.
    public mutating func push(_ target: DiskItem) {
        let targetPath = Self.canonicalPath(target.url)

        if let cur = current, Self.canonicalPath(cur.url) == targetPath {
            current = target
            return
        }

        if let existingIndex = history.firstIndex(where: { Self.canonicalPath($0.url) == targetPath }) {
            history = Array(history.prefix(upTo: existingIndex))
            current = target
            return
        }

        if let cur = current {
            let curPath = Self.canonicalPath(cur.url)
            if history.last.map({ Self.canonicalPath($0.url) }) != curPath {
                history.append(cur)
            }
        }
        current = target
    }

    /// Updates the currently displayed folder in-place (e.g., progressive size updates or rescan) without altering `history`.
    public mutating func replaceCurrent(with updated: DiskItem) {
        let updatedPath = Self.canonicalPath(updated.url)
        if let cur = current, Self.canonicalPath(cur.url) == updatedPath {
            current = updated
        } else if current == nil {
            current = updated
        }
    }

    @discardableResult
    public mutating func goBack() -> DiskItem? {
        guard let previous = history.popLast() else { return nil }
        current = previous
        return previous
    }

    @discardableResult
    public mutating func jumpTo(url: URL) -> DiskItem? {
        let targetPath = Self.canonicalPath(url)
        if let cur = current, Self.canonicalPath(cur.url) == targetPath {
            return cur
        }
        guard let index = history.firstIndex(where: { Self.canonicalPath($0.url) == targetPath }) else {
            return nil
        }
        let target = history[index]
        history = Array(history.prefix(upTo: index))
        current = target
        return target
    }

    private static func canonicalPath(_ url: URL) -> String {
        url.standardizedFileURL.path
    }
}
