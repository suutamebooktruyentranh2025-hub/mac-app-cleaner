import Foundation

public final class PythonPackageScanner: LibraryProvider, Sendable {
    public let category: LibraryCategory = .python
    private let searchPaths: [URL]

    public init(searchPaths: [URL]? = nil) {
        if let paths = searchPaths {
            self.searchPaths = paths
        } else {
            var defaultPaths: [URL] = []
            let home = NSHomeDirectory()
            let fileManager = FileManager.default

            // 1. System/Admin Python paths
            let libPython = URL(fileURLWithPath: "/Library/Python")
            if let vers = try? fileManager.contentsOfDirectory(at: libPython, includingPropertiesForKeys: nil) {
                for v in vers {
                    defaultPaths.append(v.appendingPathComponent("site-packages"))
                }
            }

            // 2. User Python paths
            let userPython = URL(fileURLWithPath: "\(home)/Library/Python")
            if let vers = try? fileManager.contentsOfDirectory(at: userPython, includingPropertiesForKeys: nil) {
                for v in vers {
                    defaultPaths.append(v.appendingPathComponent("lib/python/site-packages"))
                }
            }

            // 3. Homebrew Python paths
            let brewLib = URL(fileURLWithPath: "/opt/homebrew/lib")
            if let items = try? fileManager.contentsOfDirectory(at: brewLib, includingPropertiesForKeys: nil) {
                for item in items where item.lastPathComponent.hasPrefix("python") {
                    defaultPaths.append(item.appendingPathComponent("site-packages"))
                }
            }

            self.searchPaths = defaultPaths
        }
    }

    public func scanLibraries() async -> [InstalledLibrary] {
        var results: [InstalledLibrary] = []
        let fileManager = FileManager.default

        for sitePackages in searchPaths {
            guard fileManager.fileExists(atPath: sitePackages.path) else { continue }
            guard let contents = try? fileManager.contentsOfDirectory(
                at: sitePackages,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            let distInfos = contents.filter { $0.lastPathComponent.hasSuffix(".dist-info") }

            for dist in distInfos {
                let metadataURL = dist.appendingPathComponent("METADATA")
                guard fileManager.fileExists(atPath: metadataURL.path),
                      let content = try? String(contentsOf: metadataURL, encoding: .utf8) else {
                    continue
                }

                var name: String?
                var version: String?
                var summary: String?

                // Stop parsing at the first blank line so body text cannot override RFC 822 headers.
                for rawLine in content.components(separatedBy: .newlines) {
                    let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                    if line.isEmpty { break }

                    if line.hasPrefix("Name: ") {
                        name = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                    } else if line.hasPrefix("Version: ") {
                        version = String(line.dropFirst(9)).trimmingCharacters(in: .whitespaces)
                    } else if line.hasPrefix("Summary: ") {
                        summary = String(line.dropFirst(9)).trimmingCharacters(in: .whitespaces)
                    }
                }

                guard let pkgName = name, !pkgName.isEmpty else { continue }

                var associatedURLs: [URL] = []
                var seenPaths: Set<String> = []

                func addIfExists(_ candidate: URL) {
                    let std = candidate.standardized.path
                    guard !seenPaths.contains(std), fileManager.fileExists(atPath: candidate.path) else { return }
                    seenPaths.insert(std)
                    associatedURLs.append(candidate)
                }

                // 1. Resolve via top_level.txt if present (reject path traversal/separators)
                let topLevelURL = dist.appendingPathComponent("top_level.txt")
                if let topLevelText = try? String(contentsOf: topLevelURL, encoding: .utf8) {
                    for line in topLevelText.components(separatedBy: .newlines) {
                        let entry = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !entry.isEmpty,
                              entry != ".",
                              entry != "..",
                              !entry.contains("/"),
                              !entry.contains("\\") else {
                            continue
                        }
                        addIfExists(sitePackages.appendingPathComponent(entry))
                        addIfExists(sitePackages.appendingPathComponent("\(entry).py"))
                    }
                }

                // 2. Fallback to exact name and underscore-normalized name
                let normalized = pkgName.replacingOccurrences(of: "-", with: "_")
                addIfExists(sitePackages.appendingPathComponent(pkgName))
                addIfExists(sitePackages.appendingPathComponent(normalized))
                addIfExists(sitePackages.appendingPathComponent("\(normalized).py"))

                let targetURL = associatedURLs.first ?? dist

                // Always include dist-info exactly once.
                var sizeURLs = associatedURLs
                let distStd = dist.standardized.path
                if !seenPaths.contains(distStd) {
                    sizeURLs.append(dist)
                }

                let totalSize = sizeURLs.reduce(Int64(0)) { acc, url in
                    acc + FileSizeCalculator.size(of: url, metric: .logical, skipHiddenFiles: true)
                }

                let lib = InstalledLibrary(
                    name: pkgName,
                    version: version,
                    category: .python,
                    installPath: targetURL,
                    size: totalSize,
                    riskLevel: .safe,
                    dependencies: [],
                    requiredBy: [],
                    descriptionText: summary ?? "Thư viện Python (pip package)",
                    isSystemProtected: false
                )
                results.append(lib)
            }
        }

        return results.sorted { $0.size > $1.size }
    }
}
