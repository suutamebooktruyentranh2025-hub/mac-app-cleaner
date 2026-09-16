import Foundation

public final class AppDiscoveryService: Sendable {
    public static let shared = AppDiscoveryService()

    private let searchDirectories: [URL]

    public init(searchDirectories: [URL]? = nil) {
        if let custom = searchDirectories {
            self.searchDirectories = custom
        } else {
            self.searchDirectories = [
                URL(fileURLWithPath: "/Applications"),
                URL(fileURLWithPath: "/System/Applications"),
                FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
            ]
        }
    }

    public func discoverInstalledApps() async -> [InstalledApp] {
        var bundleURLs: [URL] = []
        var seenResolvedPaths: Set<String> = []
        let fileManager = FileManager.default

        func appendIfUnique(_ candidate: URL) {
            let resolved = candidate.resolvingSymlinksInPath().standardized.path
            if seenResolvedPaths.insert(resolved).inserted {
                bundleURLs.append(URL(fileURLWithPath: resolved))
            }
        }

        for directory in searchDirectories {
            guard let contents = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for itemURL in contents {
                if itemURL.pathExtension == "app" {
                    appendIfUnique(itemURL)
                } else {
                    let values = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                    if values?.isDirectory == true && values?.isPackage != true {
                        if let subContents = try? fileManager.contentsOfDirectory(
                            at: itemURL,
                            includingPropertiesForKeys: nil,
                            options: [.skipsHiddenFiles]
                        ) {
                            for subURL in subContents where subURL.pathExtension == "app" {
                                appendIfUnique(subURL)
                            }
                        }
                    }
                }
            }
        }

        // Parse bundles & calculate sizes concurrently with bounded parallelism
        let maxConcurrent = max(2, min(ProcessInfo.processInfo.activeProcessorCount, 8))
        var apps: [InstalledApp] = []

        await withTaskGroup(of: InstalledApp?.self) { group in
            var index = 0
            let initialCount = min(maxConcurrent, bundleURLs.count)

            while index < initialCount {
                let url = bundleURLs[index]
                index += 1
                group.addTask {
                    guard !Task.isCancelled else { return nil }
                    return self.parseAppBundle(at: url)
                }
            }

            for await parsed in group {
                if let app = parsed {
                    apps.append(app)
                }
                if index < bundleURLs.count && !Task.isCancelled {
                    let url = bundleURLs[index]
                    index += 1
                    group.addTask {
                        guard !Task.isCancelled else { return nil }
                        return self.parseAppBundle(at: url)
                    }
                }
            }
        }

        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func parseAppBundle(at bundleURL: URL) -> InstalledApp? {
        let infoPlistURL = bundleURL.appendingPathComponent("Contents/Info.plist")
        guard let plistData = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
            return nil
        }

        let name = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? bundleURL.deletingPathExtension().lastPathComponent

        let bundleIdentifier = plist["CFBundleIdentifier"] as? String
        let version = (plist["CFBundleShortVersionString"] as? String) ?? (plist["CFBundleVersion"] as? String)
        let isSystemApp = SafetyGuardService.shared.isProtectedApp(bundleIdentifier: bundleIdentifier, bundleURL: bundleURL)

        // Mach-O binary architecture detection
        let executableName = plist["CFBundleExecutable"] as? String
        var architecture: AppArchitecture = .unknown
        if let execName = executableName, !execName.isEmpty {
            let execURL = bundleURL.appendingPathComponent("Contents/MacOS/\(execName)")
            architecture = detectArchitecture(of: execURL)
        }

        let size = FileSizeCalculator.size(of: bundleURL, metric: .allocated)
        let attrs = try? FileManager.default.attributesOfItem(atPath: bundleURL.path)
        let installDate = attrs?[.creationDate] as? Date ?? attrs?[.modificationDate] as? Date

        return InstalledApp(
            name: name,
            bundleURL: bundleURL,
            bundleIdentifier: bundleIdentifier,
            version: version,
            architecture: architecture,
            installDate: installDate,
            appSize: size,
            residualFiles: [],
            isSystemApp: isSystemApp
        )
    }

    public func detectArchitecture(of executableURL: URL) -> AppArchitecture {
        guard let handle = try? FileHandle(forReadingFrom: executableURL) else {
            return .unknown
        }
        defer { try? handle.close() }

        guard let magicData = try? handle.read(upToCount: 4), magicData.count == 4 else {
            return .unknown
        }

        let magic = magicData.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }

        // Universal Fat Binary (FAT32 and FAT64)
        if magic == 0xCAFEBABE || magic == 0xBEBAFECA || magic == 0xCAFEBABF || magic == 0xBFBAFECA {
            return .universal
        }
        // 64-bit Mach-O (arm64 or x86_64)
        if magic == 0xFEEDFACF || magic == 0xCFFAEDFE {
            if let cpuData = try? handle.read(upToCount: 4), cpuData.count == 4 {
                let cpuType = cpuData.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
                // CPU_TYPE_ARM64 = 0x0100000C
                if cpuType == 0x0100000C || cpuType == 0x0C000001 {
                    return .arm64
                }
                // CPU_TYPE_X86_64 = 0x01000007
                if cpuType == 0x01000007 || cpuType == 0x07000001 {
                    return .intel
                }
            }
            return .unknown
        }

        return .unknown
    }
}
