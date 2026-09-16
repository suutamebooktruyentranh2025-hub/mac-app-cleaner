import Foundation

public final class ResidualScanner: Sendable {
    private let libraryURL: URL
    private let systemLibraryURL: URL?
    private let safetyGuard: SafetyGuardService

    private static let genericAppNames: Set<String> = [
        "app", "mac", "apple", "system", "library", "data", "cache", "logs", "tmp", "temp"
    ]

    public init(
        customLibraryURL: URL? = nil,
        customSystemLibraryURL: URL? = nil,
        safetyGuard: SafetyGuardService = .shared
    ) {
        if let custom = customLibraryURL {
            self.libraryURL = custom
            self.systemLibraryURL = customSystemLibraryURL
        } else {
            self.libraryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
            self.systemLibraryURL = customSystemLibraryURL ?? URL(fileURLWithPath: "/Library")
        }
        self.safetyGuard = safetyGuard
    }

    public func findResidualFiles(for app: InstalledApp) async -> [RelatedFile] {
        guard let bundleID = app.bundleIdentifier, !bundleID.isEmpty else {
            return []
        }

        let appName = app.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowAppNameMatch = appName.count >= 3 && !Self.genericAppNames.contains(appName.lowercased())

        let userTargets: [(String, FileCategory, Bool)] = [
            ("Application Support", .applicationSupport, true),
            ("Caches", .caches, true),
            ("Preferences", .preferences, false),
            ("Saved Application State", .savedState, false),
            ("Containers", .containers, false),
            ("Group Containers", .groupContainers, false),
            ("Application Scripts", .applicationScripts, false),
            ("Logs", .logs, true),
            ("WebKit", .webKit, false),
            ("HTTPStorages", .httpStorages, false),
            ("LaunchAgents", .launchAgents, false)
        ]

        var results: [RelatedFile] = []
        var seenPaths: Set<String> = []
        let fileManager = FileManager.default
        let lowerBundleID = bundleID.lowercased()

        func addCandidate(_ candidate: URL, category: FileCategory) {
            guard !Task.isCancelled else { return }
            let standardized = candidate.standardized.path
            guard !seenPaths.contains(standardized) else { return }
            guard fileManager.fileExists(atPath: candidate.path) else { return }
            guard !safetyGuard.isSystemProtected(url: candidate) else { return }

            seenPaths.insert(standardized)
            let size = FileSizeCalculator.size(of: candidate, metric: .allocated)
            results.append(RelatedFile(url: candidate, size: size, category: category))
        }

        func addMatchingPlistEntries(in baseDir: URL, category: FileCategory) {
            if let entries = try? fileManager.contentsOfDirectory(
                at: baseDir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) {
                for entry in entries {
                    let name = entry.lastPathComponent.lowercased()
                    if name == lowerBundleID
                        || name == "\(lowerBundleID).plist"
                        || (name.hasPrefix("\(lowerBundleID).") && name.hasSuffix(".plist")) {
                        addCandidate(entry, category: category)
                    }
                }
            }
        }

        for (subPath, category, supportsNameMatch) in userTargets {
            if Task.isCancelled { return results.sorted { $0.size > $1.size } }
            let baseDir = libraryURL.appendingPathComponent(subPath)

            addCandidate(baseDir.appendingPathComponent(bundleID), category: category)
            addCandidate(baseDir.appendingPathComponent("\(bundleID).plist"), category: category)
            addCandidate(baseDir.appendingPathComponent("\(bundleID).savedState"), category: category)

            if supportsNameMatch && allowAppNameMatch {
                addCandidate(baseDir.appendingPathComponent(appName), category: category)
            }

            if category == .groupContainers {
                if let entries = try? fileManager.contentsOfDirectory(at: baseDir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    for entry in entries {
                        let name = entry.lastPathComponent.lowercased()
                        if name == lowerBundleID
                            || name.hasSuffix(".\(lowerBundleID)")
                            || name.contains(".\(lowerBundleID).") {
                            addCandidate(entry, category: category)
                        }
                    }
                }
            } else if category == .preferences || category == .launchAgents {
                addMatchingPlistEntries(in: baseDir, category: category)
            }
        }

        if let sysLib = systemLibraryURL {
            let systemTargets: [(String, FileCategory)] = [
                ("LaunchAgents", .launchAgents),
                ("Application Support", .applicationSupport),
                ("Preferences", .preferences),
                ("Caches", .caches)
            ]

            for (subPath, category) in systemTargets {
                if Task.isCancelled { break }
                let baseDir = sysLib.appendingPathComponent(subPath)
                addCandidate(baseDir.appendingPathComponent(bundleID), category: category)
                addCandidate(baseDir.appendingPathComponent("\(bundleID).plist"), category: category)

                if category == .launchAgents || category == .preferences {
                    addMatchingPlistEntries(in: baseDir, category: category)
                }
            }
        }

        return results.sorted { $0.size > $1.size }
    }
}
