import Foundation

public final class HomebrewScanner: LibraryProvider, Sendable {
    public let category: LibraryCategory = .homebrew
    private let cellarPaths: [URL]
    private let runBrewCLI: Bool

    public init(
        cellarPaths: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/Cellar"),
            URL(fileURLWithPath: "/usr/local/Cellar")
        ],
        runBrewCLI: Bool = true
    ) {
        self.cellarPaths = cellarPaths
        self.runBrewCLI = runBrewCLI
    }

    public func scanLibraries() async -> [InstalledLibrary] {
        var results: [InstalledLibrary] = []
        let fileManager = FileManager.default

        for cellar in cellarPaths {
            guard fileManager.fileExists(atPath: cellar.path) else { continue }
            guard let packages = try? fileManager.contentsOfDirectory(
                at: cellar,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for pkgDir in packages {
                guard (try? pkgDir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
                let name = pkgDir.lastPathComponent

                let versions = ((try? fileManager.contentsOfDirectory(at: pkgDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
                let latestVersionURL = versions.first ?? pkgDir
                let version = latestVersionURL.lastPathComponent

                let size = FileSizeCalculator.size(of: pkgDir, metric: .logical, skipHiddenFiles: true)
                let lib = InstalledLibrary(
                    name: name,
                    version: version == name ? nil : version,
                    category: .homebrew,
                    installPath: pkgDir,
                    size: size,
                    riskLevel: .safe,
                    dependencies: [],
                    requiredBy: [],
                    descriptionText: "Gói Homebrew Formula",
                    isSystemProtected: false
                )
                results.append(lib)
            }
        }

        if runBrewCLI && !results.isEmpty {
            return await enrichWithBrewCLI(libraries: results)
        }

        return results.sorted { $0.size > $1.size }
    }

    private func enrichWithBrewCLI(libraries: [InstalledLibrary]) async -> [InstalledLibrary] {
        let brewPaths = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        guard let brewExe = brewPaths.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
            return libraries.sorted { $0.size > $1.size }
        }

        do {
            let result = try await ProcessRunner.run(
                executableURL: URL(fileURLWithPath: brewExe),
                arguments: ["info", "--json=v2", "--installed"]
            )
            guard result.terminationStatus == 0,
                  let json = try? JSONSerialization.jsonObject(with: result.stdout) as? [String: Any],
                  let formulae = json["formulae"] as? [[String: Any]] else {
                return libraries.sorted { $0.size > $1.size }
            }

            let formulaDict = Dictionary(formulae.compactMap { dict -> (String, [String: Any])? in
                guard let name = dict["name"] as? String else { return nil }
                return (name, dict)
            }, uniquingKeysWith: { first, _ in first })

            let updatedLibs = libraries.map { lib -> InstalledLibrary in
                guard let info = formulaDict[lib.name] else { return lib }
                let deps = (info["dependencies"] as? [String]) ?? []
                let desc = (info["desc"] as? String) ?? lib.descriptionText
                return InstalledLibrary(
                    id: lib.id,
                    name: lib.name,
                    version: lib.version,
                    category: lib.category,
                    installPath: lib.installPath,
                    size: lib.size,
                    riskLevel: lib.riskLevel,
                    dependencies: deps,
                    requiredBy: lib.requiredBy,
                    descriptionText: desc,
                    isSystemProtected: false
                )
            }
            return updatedLibs.sorted { $0.size > $1.size }
        } catch {
            return libraries.sorted { $0.size > $1.size }
        }
    }
}
