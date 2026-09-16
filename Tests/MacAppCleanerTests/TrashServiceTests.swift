import XCTest
@testable import MacAppCleanerKit

final class TrashServiceTests: XCTestCase {
    var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("trash_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempDir.path)
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testEscapeForAppleScriptEscapesQuotesAndBackslashes() throws {
        XCTAssertEqual(
            try TrashService.escapeForAppleScript("/Applications/My \"App\"\\v1.app"),
            "/Applications/My \\\"App\\\"\\\\v1.app"
        )
        XCTAssertEqual(
            try TrashService.escapeForAppleScript("/Applications/Normal.app"),
            "/Applications/Normal.app"
        )
    }

    func testEscapeForAppleScriptRejectsControlCharacters() {
        XCTAssertThrowsError(try TrashService.escapeForAppleScript("/Applications/Bad\nApp.app"))
        XCTAssertThrowsError(try TrashService.escapeForAppleScript("/Applications/Bad\rApp.app"))
        XCTAssertThrowsError(try TrashService.escapeForAppleScript("/Applications/Bad\0App.app"))
    }

    func testTrashServiceRejectsProtectedPaths() {
        let trashService = TrashService()
        let protectedURLs = [
            URL(fileURLWithPath: "/etc/hosts"),
            URL(fileURLWithPath: "/"),
            FileManager.default.homeDirectoryForCurrentUser
        ]

        for url in protectedURLs {
            XCTAssertThrowsError(try trashService.trashItem(at: url), "Should reject \(url.path)") { error in
                guard case .systemProtected = (error as? TrashError) else {
                    XCTFail("Expected TrashError.systemProtected, got \(error)")
                    return
                }
            }
        }
    }

    func testTrashServiceNeverPermanentlyDeletesOnPermissionError() throws {
        // Place locked directory inside user home cache temp area (not /Applications or /Library)
        let homeTmp = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/macappcleaner_test_\(UUID().uuidString)")
        let lockedDir = homeTmp.appendingPathComponent("locked")
        let targetFile = lockedDir.appendingPathComponent("keepme.txt")

        let fm = FileManager.default
        try fm.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        try Data("do-not-delete".utf8).write(to: targetFile)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: lockedDir.path)

        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedDir.path)
            try? fm.removeItem(at: homeTmp)
        }

        let trashService = TrashService()
        do {
            try trashService.trashItem(at: targetFile)
            XCTFail("Expected TrashError.permissionDenied when parent directory is read-only")
        } catch let err as TrashError {
            guard case .permissionDenied = err else {
                XCTFail("Expected permissionDenied, got \(err)")
                return
            }
        }

        XCTAssertTrue(fm.fileExists(atPath: targetFile.path), "File must NOT be permanently deleted on permission error")
    }
}
