import Foundation

public final class NodePackageScanner: LibraryProvider, Sendable {
    public let category: LibraryCategory = .node
    private let searchPaths: [URL]

    public init(searchPaths: [URL]? = nil) {
        if let paths = searchPaths {
            self.searchPaths = paths
        } else {
            var defaultPaths: [URL] = [
                URL(fileURLWithPath: "/opt/homebrew/lib/node_modules"),
                URL(fileURLWithPath: "/usr/local/lib/node_modules")
            ]
            // Add NVM paths if present
            let home = NSHomeDirectory()
            let nvmDir = URL(fileURLWithPath: "\(home)/.nvm/versions/node")
            if let versions = try? FileManager.default.contentsOfDirectory(at: nvmDir, includingPropertiesForKeys: nil) {
                for ver in versions {
                    defaultPaths.append(ver.appendingPathComponent("lib/node_modules"))
                }
            }
            self.searchPaths = defaultPaths
        }
    }

    public func scanLibraries() async -> [InstalledLibrary] {
        var results: [InstalledLibrary] = []
        let fileManager = FileManager.default

        for dir in searchPaths {
            guard fileManager.fileExists(atPath: dir.path) else { continue }
            guard let contents = try? fileManager.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for moduleDir in contents {
                guard (try? moduleDir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
                let entryName = moduleDir.lastPathComponent

                // Skip npm/corepack themselves
                if entryName == "npm" || entryName == "corepack" { continue }

                // Handle scoped npm packages (@scope/package)
                if entryName.hasPrefix("@") {
                    if let scopedContents = try? fileManager.contentsOfDirectory(
                        at: moduleDir,
                        includingPropertiesForKeys: [.isDirectoryKey],
                        options: [.skipsHiddenFiles]
                    ) {
                        for pkgDir in scopedContents {
                            guard (try? pkgDir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
                            let fullName = "\(entryName)/\(pkgDir.lastPathComponent)"
                            results.append(buildLibrary(at: pkgDir, defaultName: fullName))
                        }
                    }
                    continue
                }

                results.append(buildLibrary(at: moduleDir, defaultName: entryName))
            }
        }

        return results.sorted { $0.size > $1.size }
    }

    private func buildLibrary(at moduleDir: URL, defaultName: String) -> InstalledLibrary {
        let pkgJsonURL = moduleDir.appendingPathComponent("package.json")
        var version: String?
        var desc: String?

        if FileManager.default.fileExists(atPath: pkgJsonURL.path),
           let data = try? Data(contentsOf: pkgJsonURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            version = json["version"] as? String
            desc = json["description"] as? String
        }

        let size = FileSizeCalculator.size(of: moduleDir, metric: .logical, skipHiddenFiles: true)
        return InstalledLibrary(
            name: defaultName,
            version: version,
            category: .node,
            installPath: moduleDir,
            size: size,
            riskLevel: .safe,
            dependencies: [],
            requiredBy: [],
            descriptionText: desc ?? "Gói Node.js Global Module",
            isSystemProtected: false
        )
    }
}
