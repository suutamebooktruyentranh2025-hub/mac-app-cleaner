import Foundation

public struct ReleaseAsset: Codable, Equatable, Sendable {
    public let name: String
    public let browserDownloadURL: String
    public let size: Int64

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
    }

    public init(name: String, browserDownloadURL: String, size: Int64) {
        self.name = name
        self.browserDownloadURL = browserDownloadURL
        self.size = size
    }
}

public struct GitHubRelease: Codable, Equatable, Sendable {
    public let tagName: String
    public let name: String?
    public let body: String?
    public let publishedAt: String?
    public let htmlURL: String?
    public let assets: [ReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case publishedAt = "published_at"
        case htmlURL = "html_url"
        case assets
    }

    public init(
        tagName: String,
        name: String? = nil,
        body: String? = nil,
        publishedAt: String? = nil,
        htmlURL: String? = nil,
        assets: [ReleaseAsset] = []
    ) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.publishedAt = publishedAt
        self.htmlURL = htmlURL
        self.assets = assets
    }
}

public struct UpdateCheckResult: Equatable, Sendable {
    public let hasUpdate: Bool
    public let currentVersion: String
    public let remoteVersion: String
    public let downloadURL: String?
    public let fileName: String?
    public let fileSize: Int64?
    public let changelog: String
    public let releaseDate: String
    public let releaseURL: String

    public init(
        hasUpdate: Bool,
        currentVersion: String,
        remoteVersion: String,
        downloadURL: String?,
        fileName: String?,
        fileSize: Int64?,
        changelog: String,
        releaseDate: String,
        releaseURL: String
    ) {
        self.hasUpdate = hasUpdate
        self.currentVersion = currentVersion
        self.remoteVersion = remoteVersion
        self.downloadURL = downloadURL
        self.fileName = fileName
        self.fileSize = fileSize
        self.changelog = changelog
        self.releaseDate = releaseDate
        self.releaseURL = releaseURL
    }
}

public struct UpdateDownloadProgress: Equatable, Sendable {
    public let percent: Double
    public let downloaded: Int64
    public let total: Int64

    public init(percent: Double, downloaded: Int64, total: Int64) {
        self.percent = percent
        self.downloaded = downloaded
        self.total = total
    }
}

public enum AppUpdateError: LocalizedError, Equatable, Sendable {
    case invalidDownloadURL
    case invalidFileName
    case rateLimited
    case noReleaseFound
    case httpError(Int)
    case networkError(String)
    case decodingError(String)
    case missingAsset
    case mountFailed
    case appBundleNotFound
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidDownloadURL:
            return "URL tải bản cập nhật không hợp lệ hoặc không thuộc GitHub Releases chính thức."
        case .invalidFileName:
            return "Tên tệp cập nhật không hợp lệ (chỉ chấp nhận tệp .dmg)."
        case .rateLimited:
            return "Đã vượt quá giới hạn truy vấn GitHub API (Rate Limit). Vui lòng thử lại sau ít phút."
        case .noReleaseFound:
            return "Chưa có bản phát hành (Release) nào trên GitHub."
        case .httpError(let code):
            return "GitHub API trả về lỗi HTTP \(code)."
        case .networkError(let message):
            return "Không thể kết nối đến GitHub: \(message)"
        case .decodingError(let message):
            return "Lỗi phân tích dữ liệu phiên bản từ GitHub: \(message)"
        case .missingAsset:
            return "Bản phát hành mới chưa có tệp .dmg phù hợp với kiến trúc máy hiện tại."
        case .mountFailed:
            return "Không thể mở (mount) tệp .dmg đã tải về."
        case .appBundleNotFound:
            return "Không tìm thấy tệp ứng dụng (.app) bên trong tệp .dmg."
        case .installFailed(let message):
            return "Không thể cài đặt bản cập nhật vào /Applications: \(message)"
        }
    }
}

public enum AppUpdateService {
    public static let repoOwner = "suutamebooktruyentranh2025-hub"
    public static let repoName = "MacAppCleaner"
    public static let releasesPageURL = "https://github.com/\(repoOwner)/\(repoName)/releases"
    public static let latestReleaseAPIURL = "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest"
    private static let allowedDownloadPrefix = "/\(repoOwner)/\(repoName)/releases/download/"

    public static func currentAppVersion(bundle: Bundle = .main) -> String {
        (bundle.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    public static func currentArchitecture() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    public static func validateDownloadURL(_ rawURL: String) throws {
        guard let url = URL(string: rawURL),
              url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "github.com",
              !rawURL.contains(".."),
              !url.path.contains(".."),
              url.path.hasPrefix(allowedDownloadPrefix) else {
            throw AppUpdateError.invalidDownloadURL
        }
    }

    public static func sanitizeDownloadFileName(_ fileName: String) throws -> String {
        let trimmed = fileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains(".."),
              !trimmed.contains("\0"),
              (trimmed as NSString).lastPathComponent == trimmed,
              trimmed.lowercased().hasSuffix(".dmg") else {
            throw AppUpdateError.invalidFileName
        }
        return trimmed
    }

    public static func isNewerVersion(remote: String, local: String) -> Bool {
        func parse(_ version: String) -> [Int] {
            let trimmed = version.drop(while: { !$0.isNumber })
            let core = trimmed.prefix(while: { $0 != "-" && $0 != "+" })
            return core
                .split(separator: ".")
                .map { segment in
                    let digits = segment.prefix(while: { $0.isNumber })
                    return Int(digits) ?? 0
                }
        }

        let r = parse(remote)
        let l = parse(local)
        let maxLength = max(r.count, l.count)
        for index in 0..<maxLength {
            let rv = index < r.count ? r[index] : 0
            let lv = index < l.count ? l[index] : 0
            if rv != lv {
                return rv > lv
            }
        }
        return false
    }

    public static func resolveDownloadAsset(from assets: [ReleaseAsset], arch: String) -> ReleaseAsset? {
        let lowerArch = arch.lowercased()
        let isArm = lowerArch == "arm64" || lowerArch == "aarch64"

        let dmgAssets = assets.filter { $0.name.lowercased().hasSuffix(".dmg") }
        if isArm {
            if let exact = dmgAssets.first(where: {
                let name = $0.name.lowercased()
                return name.contains("arm64") || name.contains("aarch64")
            }) {
                return exact
            }
            return dmgAssets.first(where: {
                let name = $0.name.lowercased()
                return !name.contains("x86_64") && !name.contains("x64") && !name.contains("intel")
            })
        } else {
            if let exact = dmgAssets.first(where: {
                let name = $0.name.lowercased()
                return name.contains("x86_64") || name.contains("x64") || name.contains("intel")
            }) {
                return exact
            }
            return dmgAssets.first(where: {
                let name = $0.name.lowercased()
                return !name.contains("arm64") && !name.contains("aarch64")
            })
        }
    }

    public static func checkForUpdates(
        currentVersion: String? = nil,
        arch: String? = nil,
        session: URLSession = .shared
    ) async throws -> UpdateCheckResult {
        guard let url = URL(string: latestReleaseAPIURL) else {
            throw AppUpdateError.invalidDownloadURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MacAppCleaner-Updater/1.0", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AppUpdateError.networkError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppUpdateError.networkError("Phản hồi không hợp lệ từ máy chủ.")
        }

        switch httpResponse.statusCode {
        case 200..<300:
            break
        case 403:
            throw AppUpdateError.rateLimited
        case 404:
            throw AppUpdateError.noReleaseFound
        default:
            throw AppUpdateError.httpError(httpResponse.statusCode)
        }

        let release: GitHubRelease
        do {
            release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        } catch {
            throw AppUpdateError.decodingError(error.localizedDescription)
        }

        let localVersion = (currentVersion ?? currentAppVersion()).trimmingCharacters(in: .whitespacesAndNewlines)
        let remoteVersion = String(release.tagName.drop(while: { $0 == "v" || $0 == "V" }))
        let hasUpdate = isNewerVersion(remote: remoteVersion, local: localVersion)
        let resolvedAsset = resolveDownloadAsset(from: release.assets, arch: arch ?? currentArchitecture())

        return UpdateCheckResult(
            hasUpdate: hasUpdate,
            currentVersion: localVersion,
            remoteVersion: remoteVersion,
            downloadURL: resolvedAsset?.browserDownloadURL,
            fileName: resolvedAsset?.name,
            fileSize: resolvedAsset?.size,
            changelog: release.body ?? "",
            releaseDate: release.publishedAt ?? "",
            releaseURL: release.htmlURL ?? releasesPageURL
        )
    }

    public static func downloadUpdate(
        from downloadURL: String,
        fileName: String,
        session: URLSession = .shared,
        onProgress: @escaping @Sendable (UpdateDownloadProgress) -> Void
    ) async throws -> URL {
        try validateDownloadURL(downloadURL)
        let safeFileName = try sanitizeDownloadFileName(fileName)

        guard let url = URL(string: downloadURL) else {
            throw AppUpdateError.invalidDownloadURL
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macappcleaner-update", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let destinationURL = tempDir.appendingPathComponent(safeFileName)

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try? FileManager.default.removeItem(at: destinationURL)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 300
        request.setValue("MacAppCleaner-Updater/1.0", forHTTPHeaderField: "User-Agent")

        let asyncBytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (asyncBytes, response) = try await session.bytes(for: request)
        } catch {
            throw AppUpdateError.networkError(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AppUpdateError.networkError("Phản hồi tải tệp không hợp lệ.")
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            throw AppUpdateError.httpError(httpResponse.statusCode)
        }

        let totalSize = max(httpResponse.expectedContentLength, 0)
        FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destinationURL)
        defer { try? handle.close() }

        let chunkSize = 16_384
        var buffer = Data()
        buffer.reserveCapacity(chunkSize)
        var downloaded: Int64 = 0
        var lastReportedPercent = -1.0

        do {
            for try await byte in asyncBytes {
                buffer.append(byte)
                if buffer.count >= chunkSize {
                    try handle.write(contentsOf: buffer)
                    downloaded += Int64(buffer.count)
                    buffer.removeAll(keepingCapacity: true)

                    let percent = totalSize > 0
                        ? min((Double(downloaded) / Double(totalSize)) * 100.0, 100.0)
                        : 0.0
                    if percent - lastReportedPercent >= 0.5 || totalSize == 0 {
                        lastReportedPercent = percent
                        onProgress(UpdateDownloadProgress(percent: percent, downloaded: downloaded, total: totalSize))
                    }
                }
            }

            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
                downloaded += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: false)
            }
        } catch {
            throw AppUpdateError.networkError(error.localizedDescription)
        }

        onProgress(UpdateDownloadProgress(percent: 100.0, downloaded: downloaded, total: max(totalSize, downloaded)))
        return destinationURL
    }

    public static func installUpdateAndRelaunch(
        dmgURL: URL,
        targetApplicationsDir: URL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    ) throws {
        let timestamp = Int64(Date().timeIntervalSince1970 * 1000)
        let mountPoint = URL(fileURLWithPath: "/Volumes/MacAppCleanerUpdate_\(timestamp)", isDirectory: true)

        let attach = Process()
        attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        attach.arguments = ["attach", dmgURL.path, "-mountpoint", mountPoint.path, "-nobrowse", "-quiet"]
        try attach.run()
        attach.waitUntilExit()
        guard attach.terminationStatus == 0 else {
            throw AppUpdateError.mountFailed
        }

        defer {
            let detach = Process()
            detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            detach.arguments = ["detach", mountPoint.path, "-quiet"]
            try? detach.run()
            detach.waitUntilExit()
        }

        let contents = try FileManager.default.contentsOfDirectory(
            at: mountPoint,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        guard let sourceApp = contents.first(where: { $0.pathExtension == "app" }) else {
            throw AppUpdateError.appBundleNotFound
        }

        let destinationApp = targetApplicationsDir.appendingPathComponent(sourceApp.lastPathComponent, isDirectory: true)

        do {
            if FileManager.default.fileExists(atPath: destinationApp.path) {
                try FileManager.default.removeItem(at: destinationApp)
            }
            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = [sourceApp.path, destinationApp.path]
            try ditto.run()
            ditto.waitUntilExit()
            guard ditto.terminationStatus == 0 else {
                throw AppUpdateError.installFailed("Lệnh ditto trả về mã lỗi \(ditto.terminationStatus).")
            }
        } catch let error as AppUpdateError {
            throw error
        } catch {
            throw AppUpdateError.installFailed(error.localizedDescription)
        }

        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-cr", destinationApp.path]
        try? xattr.run()
        xattr.waitUntilExit()

        let currentPID = String(ProcessInfo.processInfo.processIdentifier)
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = [
            "-c",
            "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; sleep 0.2; /usr/bin/open -n \"$2\"",
            "sh",
            currentPID,
            destinationApp.path
        ]
        relaunch.standardInput = FileHandle.nullDevice
        relaunch.standardOutput = FileHandle.nullDevice
        relaunch.standardError = FileHandle.nullDevice
        try relaunch.run()

        exit(0)
    }
}
