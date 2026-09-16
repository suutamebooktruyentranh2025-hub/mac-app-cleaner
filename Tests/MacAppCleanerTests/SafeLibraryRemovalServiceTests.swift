import XCTest
@testable import MacAppCleanerKit

final class SafeLibraryRemovalServiceTests: XCTestCase {
    var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testRejectsSystemProtectedLibrary() async {
        let protectedLib = InstalledLibrary(
            name: "AppleCore",
            version: "1.0",
            category: .frameworks,
            installPath: URL(fileURLWithPath: "/System/Library/Frameworks/AppleCore.framework"),
            size: 100,
            riskLevel: .systemProtected,
            isSystemProtected: true
        )

        let service = SafeLibraryRemovalService.shared
        do {
            try await service.removeLibrary(protectedLib)
            XCTFail("Should have thrown error for protected library")
        } catch {
            XCTAssertTrue(error is LibraryRemovalError)
        }
    }

    func testTrashesFilesystemLibrarySafely() async throws {
        let sampleFile = tempDir.appendingPathComponent("TestPlugin.vst3")
        try "dummy vst content".data(using: .utf8)!.write(to: sampleFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sampleFile.path))

        let lib = InstalledLibrary(
            name: "TestPlugin.vst3",
            version: "1.0",
            category: .audioPlugins,
            installPath: sampleFile,
            size: 100,
            riskLevel: .safe,
            isSystemProtected: false
        )

        let service = SafeLibraryRemovalService.shared
        try await service.removeLibrary(lib)

        // Item should no longer exist at original path (moved to Trash)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sampleFile.path))
    }

    func testRejectsDangerousCLIPackageNames() async {
        final class CallRecorder: @unchecked Sendable {
            var calls: [(String, [String])] = []
        }
        let recorder = CallRecorder()
        let service = SafeLibraryRemovalService(
            commandRunner: { exe, args in
                recorder.calls.append((exe.path, args))
                return ProcessResult(terminationStatus: 0, stdout: Data(), stderr: Data())
            },
            executableFinder: { _ in "/usr/bin/true" }
        )

        let badNames = ["--force", "-rf", "foo\nbar", ""]
        for bad in badNames {
            let lib = InstalledLibrary(
                name: bad,
                version: "1.0",
                category: .homebrew,
                installPath: tempDir.appendingPathComponent("pkg"),
                size: 10,
                riskLevel: .safe
            )
            do {
                try await service.removeLibrary(lib)
                XCTFail("Expected rejection for package name: \(bad)")
            } catch let error as LibraryRemovalError {
                guard case .executionFailed = error else {
                    XCTFail("Expected executionFailed, got \(error)")
                    return
                }
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
        XCTAssertTrue(recorder.calls.isEmpty, "CLI runner must never be invoked for invalid names")
    }

    func testPassesDoubleDashBeforePackageNameForBrewNpmPip() async throws {
        final class CallRecorder: @unchecked Sendable {
            var calls: [[String]] = []
        }
        let recorder = CallRecorder()
        let service = SafeLibraryRemovalService(
            commandRunner: { _, args in
                recorder.calls.append(args)
                return ProcessResult(terminationStatus: 0, stdout: Data(), stderr: Data())
            },
            executableFinder: { _ in "/usr/bin/true" }
        )

        let brewLib = InstalledLibrary(name: "wget", version: "1.21", category: .homebrew, installPath: tempDir.appendingPathComponent("wget"), size: 10, riskLevel: .safe)
        let nodeLib = InstalledLibrary(name: "@scope/pkg", version: "1.0", category: .node, installPath: tempDir.appendingPathComponent("pkg"), size: 10, riskLevel: .safe)
        let pipLib = InstalledLibrary(name: "requests", version: "2.31", category: .python, installPath: tempDir.appendingPathComponent("requests"), size: 10, riskLevel: .safe)

        try await service.removeLibrary(brewLib)
        try await service.removeLibrary(nodeLib)
        try await service.removeLibrary(pipLib)

        XCTAssertEqual(recorder.calls, [
            ["uninstall", "--", "wget"],
            ["uninstall", "-g", "--", "@scope/pkg"],
            ["uninstall", "-y", "--", "requests"]
        ])
    }

    func testOllamaFailureDoesNotTrashManifestFile() async throws {
        let manifestURL = tempDir.appendingPathComponent("qwen-manifest")
        try Data("{}".utf8).write(to: manifestURL)

        let service = SafeLibraryRemovalService(
            commandRunner: { _, _ in
                ProcessResult(terminationStatus: 1, stdout: Data(), stderr: Data("ollama error".utf8))
            },
            executableFinder: { name in name == "ollama" ? "/usr/local/bin/ollama" : nil }
        )

        let ollamaLib = InstalledLibrary(
            name: "qwen2.5:7b",
            version: "7b",
            category: .aiModels,
            installPath: manifestURL,
            size: 4_000_000_000,
            riskLevel: .safe,
            descriptionText: "Mô hình Ollama (Tệp manifest & layer blobs)"
        )

        do {
            try await service.removeLibrary(ollamaLib)
            XCTFail("Expected Ollama failure to throw")
        } catch let err as LibraryRemovalError {
            guard case .executionFailed = err else {
                XCTFail("Expected executionFailed, got \(err)")
                return
            }
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: manifestURL.path), "Ollama manifest must NOT be trashed when ollama rm fails")
    }
}
