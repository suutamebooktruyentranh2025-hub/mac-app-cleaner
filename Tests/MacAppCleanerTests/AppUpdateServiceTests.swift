import XCTest
import Foundation
@testable import MacAppCleanerKit

private final class MockUpdateURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var _handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    static func setHandler(_ handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?) {
        lock.lock()
        _handler = handler
        lock.unlock()
    }

    private static func currentHandler() -> (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))? {
        lock.lock()
        defer { lock.unlock() }
        return _handler
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.currentHandler() else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class AppUpdateServiceTests: XCTestCase {
    override func tearDown() {
        MockUpdateURLProtocol.setHandler(nil)
        super.tearDown()
    }

    private func makeMockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockUpdateURLProtocol.self]
        return URLSession(configuration: config)
    }

    func testIsNewerVersion() {
        XCTAssertTrue(AppUpdateService.isNewerVersion(remote: "1.0.1", local: "1.0.0"))
        XCTAssertTrue(AppUpdateService.isNewerVersion(remote: "v1.2.0", local: "1.1.9"))
        XCTAssertTrue(AppUpdateService.isNewerVersion(remote: "V2.0.0", local: "1.9.9"))
        XCTAssertTrue(AppUpdateService.isNewerVersion(remote: "1.1", local: "1.0.9"))
        XCTAssertTrue(AppUpdateService.isNewerVersion(remote: "1.0.1-beta.1", local: "1.0.0"))
        XCTAssertFalse(AppUpdateService.isNewerVersion(remote: "1.0.0", local: "1.0.0"))
        XCTAssertFalse(AppUpdateService.isNewerVersion(remote: "v1.0.0", local: "1.0"))
        XCTAssertFalse(AppUpdateService.isNewerVersion(remote: "0.9.9", local: "1.0.0"))
        XCTAssertFalse(AppUpdateService.isNewerVersion(remote: "1.0.0-rc.1", local: "1.0.0"))
    }

    func testResolveDownloadAsset() {
        let armAsset = ReleaseAsset(
            name: "MacAppCleaner-1.1.0-arm64.dmg",
            browserDownloadURL: "https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/v1.1.0/MacAppCleaner-1.1.0-arm64.dmg",
            size: 3_500_000
        )
        let intelAsset = ReleaseAsset(
            name: "MacAppCleaner-1.1.0-x86_64.dmg",
            browserDownloadURL: "https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/v1.1.0/MacAppCleaner-1.1.0-x86_64.dmg",
            size: 3_600_000
        )
        let universalAsset = ReleaseAsset(
            name: "MacAppCleaner-1.1.0.dmg",
            browserDownloadURL: "https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/v1.1.0/MacAppCleaner-1.1.0.dmg",
            size: 4_000_000
        )
        let checksumAsset = ReleaseAsset(
            name: "SHA256SUMS.txt",
            browserDownloadURL: "https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/v1.1.0/SHA256SUMS.txt",
            size: 128
        )

        XCTAssertEqual(
            AppUpdateService.resolveDownloadAsset(from: [checksumAsset, intelAsset, armAsset], arch: "arm64"),
            armAsset
        )
        XCTAssertEqual(
            AppUpdateService.resolveDownloadAsset(from: [checksumAsset, intelAsset, universalAsset], arch: "arm64"),
            universalAsset
        )
        XCTAssertEqual(
            AppUpdateService.resolveDownloadAsset(from: [checksumAsset, armAsset, intelAsset], arch: "x86_64"),
            intelAsset
        )
        XCTAssertEqual(
            AppUpdateService.resolveDownloadAsset(from: [checksumAsset, armAsset, universalAsset], arch: "x86_64"),
            universalAsset
        )
        XCTAssertNil(
            AppUpdateService.resolveDownloadAsset(from: [checksumAsset], arch: "arm64")
        )
        XCTAssertNil(
            AppUpdateService.resolveDownloadAsset(from: [intelAsset], arch: "arm64")
        )
    }

    func testValidateDownloadURL() {
        XCTAssertNoThrow(
            try AppUpdateService.validateDownloadURL(
                "https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/v1.1.0/MacAppCleaner-1.1.0-arm64.dmg"
            )
        )
        XCTAssertThrowsError(
            try AppUpdateService.validateDownloadURL(
                "http://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/v1.1.0/MacAppCleaner-1.1.0-arm64.dmg"
            )
        )
        XCTAssertThrowsError(
            try AppUpdateService.validateDownloadURL(
                "https://evil.example.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/v1.1.0/app.dmg"
            )
        )
        XCTAssertThrowsError(
            try AppUpdateService.validateDownloadURL(
                "https://github.com/other-owner/MacAppCleaner/releases/download/v1.1.0/app.dmg"
            )
        )
        XCTAssertThrowsError(
            try AppUpdateService.validateDownloadURL(
                "https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/v1.1.0/../../evil.dmg"
            )
        )
    }

    func testSanitizeDownloadFileName() {
        XCTAssertEqual(
            try AppUpdateService.sanitizeDownloadFileName("MacAppCleaner-1.1.0-arm64.dmg"),
            "MacAppCleaner-1.1.0-arm64.dmg"
        )
        XCTAssertThrowsError(try AppUpdateService.sanitizeDownloadFileName("../evil.dmg"))
        XCTAssertThrowsError(try AppUpdateService.sanitizeDownloadFileName("sub/app.dmg"))
        XCTAssertThrowsError(try AppUpdateService.sanitizeDownloadFileName("app\\evil.dmg"))
        XCTAssertThrowsError(try AppUpdateService.sanitizeDownloadFileName("script.sh"))
        XCTAssertThrowsError(try AppUpdateService.sanitizeDownloadFileName("   "))
    }

    func testCheckForUpdatesParsesNewerRelease() async throws {
        let json = """
        {
          "tag_name": "v1.2.0",
          "name": "MacAppCleaner 1.2.0",
          "body": "- Sửa lỗi reopen window\\n- Thêm auto-update",
          "published_at": "2026-12-23T09:00:00Z",
          "html_url": "https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/tag/v1.2.0",
          "assets": [
            {
              "name": "MacAppCleaner-1.2.0-arm64.dmg",
              "browser_download_url": "https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/v1.2.0/MacAppCleaner-1.2.0-arm64.dmg",
              "size": 3456789
            }
          ]
        }
        """.data(using: .utf8)!

        MockUpdateURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, json)
        }

        let result = try await AppUpdateService.checkForUpdates(
            currentVersion: "1.0.0",
            arch: "arm64",
            session: makeMockSession()
        )

        XCTAssertTrue(result.hasUpdate)
        XCTAssertEqual(result.currentVersion, "1.0.0")
        XCTAssertEqual(result.remoteVersion, "1.2.0")
        XCTAssertEqual(result.fileName, "MacAppCleaner-1.2.0-arm64.dmg")
        XCTAssertEqual(result.fileSize, 3456789)
        XCTAssertEqual(
            result.downloadURL,
            "https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/download/v1.2.0/MacAppCleaner-1.2.0-arm64.dmg"
        )
        XCTAssertEqual(result.changelog, "- Sửa lỗi reopen window\n- Thêm auto-update")
        XCTAssertEqual(result.releaseURL, "https://github.com/suutamebooktruyentranh2025-hub/MacAppCleaner/releases/tag/v1.2.0")
    }

    func testCheckForUpdatesReturnsFalseWhenUpToDate() async throws {
        let json = """
        {
          "tag_name": "v1.0.0",
          "assets": []
        }
        """.data(using: .utf8)!

        MockUpdateURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, json)
        }

        let result = try await AppUpdateService.checkForUpdates(
            currentVersion: "1.0.0",
            arch: "arm64",
            session: makeMockSession()
        )

        XCTAssertFalse(result.hasUpdate)
        XCTAssertEqual(result.remoteVersion, "1.0.0")
    }

    func testCheckForUpdatesHandlesRateLimitAndNotFound() async {
        MockUpdateURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 403,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data())
        }

        do {
            _ = try await AppUpdateService.checkForUpdates(
                currentVersion: "1.0.0",
                arch: "arm64",
                session: makeMockSession()
            )
            XCTFail("Expected rateLimited error")
        } catch let error as AppUpdateError {
            XCTAssertEqual(error, .rateLimited)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        MockUpdateURLProtocol.setHandler { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 404,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data())
        }

        do {
            _ = try await AppUpdateService.checkForUpdates(
                currentVersion: "1.0.0",
                arch: "arm64",
                session: makeMockSession()
            )
            XCTFail("Expected noReleaseFound error")
        } catch let error as AppUpdateError {
            XCTAssertEqual(error, .noReleaseFound)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
