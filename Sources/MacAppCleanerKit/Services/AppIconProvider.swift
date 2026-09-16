import Foundation
import AppKit
import UniformTypeIdentifiers

public final class AppIconProvider: @unchecked Sendable {
    public static let shared = AppIconProvider()
    private let cache = NSCache<NSString, NSImage>()

    private static let packageExtensions: Set<String> = [
        "app", "framework", "bundle", "prefpane", "qlgenerator",
        "vst", "vst3", "component", "xcodeproj", "xcworkspace", "photoslibrary"
    ]

    private static let specialFolderNames: Set<String> = [
        "Applications", "Desktop", "Documents", "Downloads", "Library",
        "Movies", "Music", "Pictures", "Public", "System", "Users"
    ]

    public init(countLimit: Int = 2000) {
        cache.countLimit = countLimit
    }

    public func icon(for url: URL, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        let key = NSString(string: "\(url.path)_\(Int(size.width))x\(Int(size.height))")
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let baseIcon = NSWorkspace.shared.icon(forFile: url.path)
        let resized = resize(baseIcon, to: size)
        cache.setObject(resized, forKey: key)
        return resized
    }

    /// High-throughput icon lookup for large scrollable lists.
    /// Reuses cached UTType/folder icons to avoid per-row IconServices IPC on the main thread,
    /// falling back to per-path lookup only for packages (.app/.framework/...) and special macOS folders.
    public func fastIcon(for url: URL, isDirectory: Bool, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        let ext = url.pathExtension.lowercased()
        let w = Int(size.width)
        let h = Int(size.height)

        if Self.packageExtensions.contains(ext) {
            return icon(for: url, size: size)
        }

        if isDirectory {
            let name = url.lastPathComponent
            if name.isEmpty || Self.specialFolderNames.contains(name) {
                return icon(for: url, size: size)
            }
            let key = NSString(string: "__folder___\(w)x\(h)")
            if let cached = cache.object(forKey: key) {
                return cached
            }
            let folderIcon = resize(NSWorkspace.shared.icon(for: .folder), to: size)
            cache.setObject(folderIcon, forKey: key)
            return folderIcon
        }

        let extKey = ext.isEmpty ? "__generic__" : ext
        let key = NSString(string: "__ext__.\(extKey)_\(w)x\(h)")
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let utType = ext.isEmpty ? UTType.data : (UTType(filenameExtension: ext) ?? .data)
        let fileIcon = resize(NSWorkspace.shared.icon(for: utType), to: size)
        cache.setObject(fileIcon, forKey: key)
        return fileIcon
    }

    public func icon(forPath path: String, size: CGSize = CGSize(width: 64, height: 64)) -> NSImage {
        icon(for: URL(fileURLWithPath: path), size: size)
    }

    public func clearCache() {
        cache.removeAllObjects()
    }

    private func resize(_ baseIcon: NSImage, to size: CGSize) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            baseIcon.draw(
                in: rect,
                from: NSRect(origin: .zero, size: baseIcon.size),
                operation: .copy,
                fraction: 1.0
            )
            return true
        }
    }
}
