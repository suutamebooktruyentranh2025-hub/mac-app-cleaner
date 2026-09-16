import XCTest
@testable import MacAppCleanerKit

final class DiskScannerTests: XCTestCase {
    let fileManager = FileManager.default
    var tempDirectory: URL!

    override func setUpWithError() throws {
        tempDirectory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fileManager.removeItem(at: tempDirectory)
    }

    func testScanDirectoryComputesHierarchyAndSizes() async throws {
        // Create subdirectories and dummy files
        let folderA = tempDirectory.appendingPathComponent("FolderA")
        try fileManager.createDirectory(at: folderA, withIntermediateDirectories: true)
        let dataA = Data(repeating: 0x41, count: 5000)
        try dataA.write(to: folderA.appendingPathComponent("fileA.bin"))

        let folderB = tempDirectory.appendingPathComponent("FolderB")
        try fileManager.createDirectory(at: folderB, withIntermediateDirectories: true)
        let dataB = Data(repeating: 0x42, count: 2000)
        try dataB.write(to: folderB.appendingPathComponent("fileB.bin"))

        let service = DiskScannerService()
        let result = try await service.scanDirectory(url: tempDirectory, maxDepth: 2)

        XCTAssertTrue(result.isDirectory)
        XCTAssertGreaterThanOrEqual(result.size, 7000)
        XCTAssertNotNil(result.children)
        XCTAssertEqual(result.children?.count, 2)
        // Children should be sorted descending by size
        XCTAssertEqual(result.children?.first?.name, "FolderA")
    }

    func testFindLargeFiles() async throws {
        let largeFile = tempDirectory.appendingPathComponent("large.bin")
        try Data(repeating: 0xFF, count: 1024 * 1024).write(to: largeFile) // 1MB

        let smallFile = tempDirectory.appendingPathComponent("small.txt")
        try Data("small".utf8).write(to: smallFile)

        let service = DiskScannerService()
        let largeFiles = await service.findLargeFiles(at: tempDirectory, minSizeBytes: 500 * 1024)

        XCTAssertEqual(largeFiles.count, 1)
        XCTAssertEqual(largeFiles.first?.name, "large.bin")
    }

    func testScanDirectoryIncludeHiddenFiles() async throws {
        let hiddenFolder = tempDirectory.appendingPathComponent(".hiddenFolder")
        try fileManager.createDirectory(at: hiddenFolder, withIntermediateDirectories: true)
        try Data(repeating: 0x01, count: 100).write(to: hiddenFolder.appendingPathComponent("data.bin"))

        let visibleFolder = tempDirectory.appendingPathComponent("VisibleFolder")
        try fileManager.createDirectory(at: visibleFolder, withIntermediateDirectories: true)

        let service = DiskScannerService()

        // By default, hidden files are skipped
        let defaultResult = try await service.scanDirectory(url: tempDirectory, includeHiddenFiles: false)
        XCTAssertEqual(defaultResult.children?.count, 1)
        XCTAssertEqual(defaultResult.children?.first?.name, "VisibleFolder")

        // When includeHiddenFiles is true, hidden items are returned
        let withHiddenResult = try await service.scanDirectory(url: tempDirectory, includeHiddenFiles: true)
        let names = withHiddenResult.children?.map { $0.name } ?? []
        XCTAssertTrue(names.contains(".hiddenFolder"))
        XCTAssertTrue(names.contains("VisibleFolder"))
    }

    func testFindLargeFilesInHiddenDirectories() async throws {
        let hiddenDir = tempDirectory.appendingPathComponent(".ollama/models/blobs")
        try fileManager.createDirectory(at: hiddenDir, withIntermediateDirectories: true)
        let hiddenModelFile = hiddenDir.appendingPathComponent("sha256-mockblob")
        try Data(repeating: 0xAA, count: 1024 * 1024).write(to: hiddenModelFile) // 1MB

        let service = DiskScannerService()

        // With includeHiddenFiles: true, should detect the large file in .ollama
        let found = await service.findLargeFiles(at: tempDirectory, minSizeBytes: 500 * 1024, includeHiddenFiles: true)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.name, "sha256-mockblob")

        // With includeHiddenFiles: false, should skip hidden directories
        let skipped = await service.findLargeFiles(at: tempDirectory, minSizeBytes: 500 * 1024, includeHiddenFiles: false)
        XCTAssertEqual(skipped.count, 0)
    }

    func testScanDirectoryWithHiddenCaltrashAndCalnotes() async throws {
        let caltrash = tempDirectory.appendingPathComponent(".caltrash")
        try fileManager.createDirectory(at: caltrash, withIntermediateDirectories: true)
        try Data(repeating: 0xBB, count: 5000).write(to: caltrash.appendingPathComponent("book.mobi"))

        let calnotes = tempDirectory.appendingPathComponent(".calnotes")
        try fileManager.createDirectory(at: calnotes, withIntermediateDirectories: true)
        try Data(repeating: 0xCC, count: 1000).write(to: calnotes.appendingPathComponent("notes.json"))

        let visibleFile = tempDirectory.appendingPathComponent("metadata.db")
        try Data(repeating: 0xDD, count: 2000).write(to: visibleFile)

        let service = DiskScannerService()

        // 1. When includeHiddenFiles is false: only metadata.db is shown
        let withoutHidden = try await service.scanDirectory(url: tempDirectory, includeHiddenFiles: false)
        XCTAssertEqual(withoutHidden.children?.count, 1)
        XCTAssertEqual(withoutHidden.children?.first?.name, "metadata.db")

        // 2. When includeHiddenFiles is true: .caltrash and .calnotes are shown, sorted by size descending (.caltrash 5000 > metadata.db 2000 > .calnotes 1000)
        let withHidden = try await service.scanDirectory(url: tempDirectory, includeHiddenFiles: true)
        let names = withHidden.children?.map { $0.name } ?? []
        XCTAssertTrue(names.contains(".caltrash"))
        XCTAssertTrue(names.contains(".calnotes"))
        XCTAssertTrue(names.contains("metadata.db"))
        XCTAssertEqual(withHidden.children?.first?.name, ".caltrash")

        let caltrashItem = withHidden.children?.first(where: { $0.name == ".caltrash" })
        XCTAssertTrue(caltrashItem?.isHidden == true)
        let visibleItem = withHidden.children?.first(where: { $0.name == "metadata.db" })
        XCTAssertFalse(visibleItem?.isHidden == true)
    }

    func testDiskItemIsHiddenDetectionAndCodableBackwardsCompatibility() throws {
        let visibleURL = URL(fileURLWithPath: "/Users/admin/Documents")
        let hiddenURL = URL(fileURLWithPath: "/Users/admin/.Trash")

        let visible = DiskItem(url: visibleURL, name: "Documents", isDirectory: true, size: 100)
        let hidden = DiskItem(url: hiddenURL, name: ".Trash", isDirectory: true, size: 200)

        XCTAssertFalse(visible.isHidden)
        XCTAssertTrue(hidden.isHidden)

        // Test backward-compatible JSON decoding without isHidden field
        let jsonWithoutIsHidden = """
        {
            "id": "\(UUID().uuidString)",
            "url": "file:///Users/admin/.secret",
            "name": ".secret",
            "isDirectory": false,
            "size": 50,
            "isProtected": false
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(DiskItem.self, from: jsonWithoutIsHidden)
        XCTAssertTrue(decoded.isHidden)
        XCTAssertEqual(decoded.name, ".secret")

        // Round-trip encoding/decoding
        let encoded = try JSONEncoder().encode(hidden)
        let roundTrip = try JSONDecoder().decode(DiskItem.self, from: encoded)
        XCTAssertTrue(roundTrip.isHidden)
        XCTAssertEqual(roundTrip.name, ".Trash")
    }

    func testConcurrentDirectoryScanWithMultipleSubfoldersAndHiddenFiles() async throws {
        // Create 5 folders: 2 hidden, 3 visible
        for i in 1...3 {
            let folder = tempDirectory.appendingPathComponent("Folder_\(i)")
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(repeating: UInt8(i), count: i * 1000).write(to: folder.appendingPathComponent("data.bin"))
        }
        for i in 1...2 {
            let hiddenFolder = tempDirectory.appendingPathComponent(".hidden_\(i)")
            try fileManager.createDirectory(at: hiddenFolder, withIntermediateDirectories: true)
            try Data(repeating: 0xFF, count: i * 2000).write(to: hiddenFolder.appendingPathComponent("file.bin"))
        }

        let service = DiskScannerService()

        // 1. Without hidden
        let noHidden = try await service.scanDirectory(url: tempDirectory, includeHiddenFiles: false)
        XCTAssertEqual(noHidden.children?.count, 3)
        XCTAssertFalse(noHidden.children?.contains(where: { $0.name.hasPrefix(".") }) ?? true)

        // 2. With hidden
        let withHidden = try await service.scanDirectory(url: tempDirectory, includeHiddenFiles: true)
        XCTAssertEqual(withHidden.children?.count, 5)
        let hiddenItems = withHidden.children?.filter { $0.isHidden } ?? []
        XCTAssertEqual(hiddenItems.count, 2)
    }

    func testScanDirectoryMeasuresPackageBundlesAccurately() async throws {
        let appsDir = tempDirectory.appendingPathComponent("Apps")
        let macOSDir = appsDir.appendingPathComponent("Demo.app/Contents/MacOS")
        try fileManager.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        try Data(repeating: 0x5A, count: 120_000).write(to: macOSDir.appendingPathComponent("Demo"))

        let service = DiskScannerService()
        let result = try await service.scanDirectory(url: tempDirectory)
        let appsItem = try XCTUnwrap(result.children?.first(where: { $0.name == "Apps" }))

        XCTAssertGreaterThanOrEqual(appsItem.size, 120_000, "Folder containing .app package must include package contents")
    }

    func testScanDirectoryDoesNotFollowDirectorySymlinks() async throws {
        let externalDir = fileManager.temporaryDirectory.appendingPathComponent("ext_\(UUID().uuidString)")
        try fileManager.createDirectory(at: externalDir, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: externalDir) }

        try Data(repeating: 0x77, count: 100_000).write(to: externalDir.appendingPathComponent("huge.bin"))
        let linkURL = tempDirectory.appendingPathComponent("linkToOutside")
        try fileManager.createSymbolicLink(at: linkURL, withDestinationURL: externalDir)

        let service = DiskScannerService()
        let result = try await service.scanDirectory(url: tempDirectory)
        let linkItem = try XCTUnwrap(result.children?.first(where: { $0.name == "linkToOutside" }))

        XCTAssertFalse(linkItem.isDirectory)
        XCTAssertEqual(linkItem.size, 0)
    }

    func testFindLargeFilesRespectsTaskCancellation() async throws {
        for i in 0..<20 {
            let fileURL = tempDirectory.appendingPathComponent("big_\(i).bin")
            try Data(repeating: 0x01, count: 64 * 1024).write(to: fileURL)
        }

        let rootURL = tempDirectory!
        let service = DiskScannerService()
        let task = Task { () -> [DiskItem] in
            withUnsafeCurrentTask { $0?.cancel() }
            return await service.findLargeFiles(at: rootURL, minSizeBytes: 1024)
        }

        let files = await task.value
        XCTAssertEqual(files.count, 0, "Cancelled findLargeFiles should return promptly with empty results")
    }

    func testFindLargeFilesSkipsFilesInsideAppPackages() async throws {
        let appMacOS = tempDirectory.appendingPathComponent("BigApp.app/Contents/MacOS")
        try fileManager.createDirectory(at: appMacOS, withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 600 * 1024).write(to: appMacOS.appendingPathComponent("BigBinary"))

        let standaloneFile = tempDirectory.appendingPathComponent("movie.mp4")
        try Data(repeating: 0xBB, count: 600 * 1024).write(to: standaloneFile)

        let service = DiskScannerService()
        let largeFiles = await service.findLargeFiles(at: tempDirectory, minSizeBytes: 500 * 1024)
        XCTAssertEqual(largeFiles.map(\.name), ["movie.mp4"], "findLargeFiles must not surface internal files inside .app packages")

        let scanned = try await service.scanDirectory(url: tempDirectory)
        let appItem = try XCTUnwrap(scanned.children?.first(where: { $0.name == "BigApp.app" }))
        XCTAssertGreaterThanOrEqual(appItem.size, 600 * 1024, "scanDirectory must still measure full .app package size")
    }

    func testScanDirectoryTreeBuildsMultiLevelNodeIndexWithAccurateSizes() async throws {
        let cachesApp = tempDirectory.appendingPathComponent("Library/Caches/AppA")
        let logsDir = tempDirectory.appendingPathComponent("Library/Logs")
        let appMacOS = tempDirectory.appendingPathComponent("Apps/Demo.app/Contents/MacOS")
        try fileManager.createDirectory(at: cachesApp, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: logsDir, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: appMacOS, withIntermediateDirectories: true)

        try Data(repeating: 0x11, count: 50_000).write(to: cachesApp.appendingPathComponent("data.bin"))
        try Data(repeating: 0x22, count: 10_000).write(to: logsDir.appendingPathComponent("app.log"))
        try Data(repeating: 0x33, count: 80_000).write(to: appMacOS.appendingPathComponent("Demo"))

        let service = DiskScannerService()
        let tree = try await service.scanDirectoryTree(url: tempDirectory, includeHiddenFiles: false, maxCachedDepth: 3)

        XCTAssertEqual(tree.root.children?.first?.name, "Apps")
        XCTAssertGreaterThanOrEqual(tree.root.size, 140_000)

        let libKey = tempDirectory.appendingPathComponent("Library").standardizedFileURL.path
        let cachesKey = tempDirectory.appendingPathComponent("Library/Caches").standardizedFileURL.path

        let cachedLibrary = try XCTUnwrap(tree.nodeIndex[libKey], "Library node should be indexed in single pass")
        XCTAssertEqual(cachedLibrary.children?.first?.name, "Caches")
        XCTAssertGreaterThanOrEqual(cachedLibrary.size, 60_000)

        let cachedCaches = try XCTUnwrap(tree.nodeIndex[cachesKey], "Library/Caches node should be indexed in single pass")
        XCTAssertEqual(cachedCaches.children?.first?.name, "AppA")
        XCTAssertGreaterThanOrEqual(cachedCaches.size, 50_000)
    }

    func testScanDirectoryQuickReturnsImmediateListingWithCalculatingFlagOnFolders() throws {
        let subDir = tempDirectory.appendingPathComponent("SubFolder")
        try fileManager.createDirectory(at: subDir, withIntermediateDirectories: true)
        try Data(repeating: 0x44, count: 40_000).write(to: subDir.appendingPathComponent("inner.bin"))
        try Data(repeating: 0x55, count: 8_000).write(to: tempDirectory.appendingPathComponent("root.bin"))

        let service = DiskScannerService()
        let quick = try service.scanDirectoryQuick(url: tempDirectory, includeHiddenFiles: false)

        let fileItem = try XCTUnwrap(quick.children?.first(where: { $0.name == "root.bin" }))
        let dirItem = try XCTUnwrap(quick.children?.first(where: { $0.name == "SubFolder" }))

        XCTAssertFalse(fileItem.isCalculatingSize)
        XCTAssertGreaterThanOrEqual(fileItem.size, 8_000)
        XCTAssertTrue(dirItem.isCalculatingSize)
        XCTAssertEqual(dirItem.size, 0)
    }

    func testScanDirectoryProgressiveEmitsUpdatesAndCompletesTree() async throws {
        for i in 1...4 {
            let folder = tempDirectory.appendingPathComponent("Folder\(i)")
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(repeating: UInt8(i), count: i * 12_000).write(to: folder.appendingPathComponent("f.bin"))
        }

        final class Counter: @unchecked Sendable {
            var count = 0
        }
        let counter = Counter()

        let service = DiskScannerService()
        let result = try await service.scanDirectoryProgressive(
            url: tempDirectory,
            includeHiddenFiles: false,
            maxCachedDepth: 2
        ) { _ in
            counter.count += 1
        }

        XCTAssertGreaterThanOrEqual(counter.count, 1)
        XCTAssertEqual(result.root.children?.first?.name, "Folder4")
        XCTAssertTrue(result.root.children?.allSatisfy { !$0.isCalculatingSize } ?? false)
        XCTAssertNotNil(result.nodeIndex[tempDirectory.appendingPathComponent("Folder4").standardizedFileURL.path])
    }

    func testCancelledScanDirectoryTreeDoesNotPolluteNodeIndex() async throws {
        let sub = tempDirectory.appendingPathComponent("BigSub")
        try fileManager.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data(repeating: 0x11, count: 10_000).write(to: sub.appendingPathComponent("a.bin"))

        let rootURL = tempDirectory!
        let service = DiskScannerService()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.scanDirectoryTree(url: rootURL, includeHiddenFiles: false, maxCachedDepth: 3)
        }

        let result = try await task.value
        XCTAssertTrue(result.nodeIndex.isEmpty, "Cancelled scan must not cache partial/corrupted nodes in nodeIndex")
    }

    func testScanDirectoryProgressiveKeepsRowOrderStableDuringPartialUpdatesAndReportsProgress() async throws {
        let specs: [(String, Int)] = [
            ("Alpha", 1_000),
            ("Beta", 20_000),
            ("Gamma", 5_000),
            ("Delta", 50_000),
            ("Epsilon", 2_000),
            ("Zeta", 100_000)
        ]
        for (name, bytes) in specs {
            let dir = tempDirectory.appendingPathComponent(name)
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data(repeating: 0x33, count: bytes).write(to: dir.appendingPathComponent("data.bin"))
        }
        try Data(repeating: 0x11, count: 1_000).write(to: tempDirectory.appendingPathComponent("readme.txt"))

        final class Collector: @unchecked Sendable {
            var updates: [DiskScanProgress] = []
        }
        let collector = Collector()

        let service = DiskScannerService()
        let result = try await service.scanDirectoryProgressive(
            url: tempDirectory,
            includeHiddenFiles: false,
            maxCachedDepth: 3,
            onProgress: { progress in
                collector.updates.append(progress)
            }
        )

        XCTAssertFalse(collector.updates.isEmpty)
        let partialUpdates = collector.updates.filter { $0.snapshot.isCalculatingSize }
        if let firstOrder = partialUpdates.first?.snapshot.children?.map(\.name) {
            for update in partialUpdates {
                XCTAssertEqual(
                    update.snapshot.children?.map(\.name),
                    firstOrder,
                    "Row order MUST remain stable while subfolders are still calculating (no row jumping)"
                )
            }
        }

        let lastProgress = try XCTUnwrap(collector.updates.last)
        XCTAssertEqual(lastProgress.totalCount, 6)
        XCTAssertEqual(lastProgress.completedCount, 6)
        XCTAssertFalse(lastProgress.snapshot.isCalculatingSize)

        // Final root is cleanly sorted descending by size
        XCTAssertEqual(result.root.children?.first?.name, "Zeta")
        XCTAssertEqual(result.root.children?.dropFirst().first?.name, "Delta")
    }
}
