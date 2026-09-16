import Foundation

public enum SafetyGuardError: Error, Equatable, Sendable {
    case systemFileProtected
    case userAccountSecretProtected
    case criticalSystemAppProtected
}

public final class SafetyGuardService: Sendable {
    public static let shared = SafetyGuardService()

    public init() {}

    private let protectedSystemPrefixes: [String] = [
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/etc",
        "/dev",
        "/private/etc",
        "/private/var/vm",
        "/private/var/db",
        "/var/vm",
        "/var/db",
        "/Library/Apple",
        "/Library/System"
    ]

    private let protectedExactSystemPaths: Set<String> = [
        "/",
        "/Applications",
        "/Library",
        "/Users",
        "/Volumes",
        "/private",
        "/private/var",
        "/var",
        "/cores",
        "/opt",
        "/tmp",
        "/private/tmp"
    ]

    private let protectedUserDirectories: [String] = [
        ".ssh",
        ".gnupg",
        "Library/Keychains",
        "Library/Accounts"
    ]

    private let protectedExactUserRelativePaths: [String] = [
        "",
        "Library",
        "Desktop",
        "Documents",
        "Downloads",
        "Applications",
        "Movies",
        "Music",
        "Pictures",
        "Public"
    ]

    public func isSystemProtected(url: URL) -> Bool {
        let candidates = candidatePaths(for: url)
        let homeURL = FileManager.default.homeDirectoryForCurrentUser
        let homePaths = Array(Set([
            homeURL.standardized.path,
            homeURL.resolvingSymlinksInPath().standardized.path
        ]))

        for path in candidates {
            if protectedExactSystemPaths.contains(path) {
                return true
            }

            for prefix in protectedSystemPrefixes {
                if path == prefix || path.hasPrefix(prefix + "/") {
                    return true
                }
            }

            for homePath in homePaths {
                for rel in protectedExactUserRelativePaths {
                    let target = rel.isEmpty ? homePath : (homePath as NSString).appendingPathComponent(rel)
                    if path == target {
                        return true
                    }
                }

                for rel in protectedUserDirectories {
                    let sensitivePath = (homePath as NSString).appendingPathComponent(rel)
                    if path == sensitivePath || path.hasPrefix(sensitivePath + "/") {
                        return true
                    }
                }
            }
        }

        return false
    }

    public func isProtectedApp(bundleIdentifier: String?, bundleURL: URL) -> Bool {
        if isSystemProtected(url: bundleURL) {
            return true
        }
        if let id = bundleIdentifier?.lowercased() {
            if id.hasPrefix("com.apple.") {
                return true
            }
        }
        return false
    }

    public func validateDeletion(url: URL) throws {
        if isSystemProtected(url: url) {
            throw SafetyGuardError.systemFileProtected
        }
    }

    private func candidatePaths(for url: URL) -> [String] {
        var paths: [String] = [url.standardized.path]

        let parentResolved = url
            .deletingLastPathComponent()
            .resolvingSymlinksInPath()
            .appendingPathComponent(url.lastPathComponent)
            .standardized
            .path
        if !paths.contains(parentResolved) {
            paths.append(parentResolved)
        }

        let isSymlink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
        if !isSymlink {
            let resolved = url.resolvingSymlinksInPath().standardized.path
            if !paths.contains(resolved) {
                paths.append(resolved)
            }
        }

        return paths
    }
}
