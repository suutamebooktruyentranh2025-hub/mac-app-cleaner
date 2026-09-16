import XCTest
@testable import MacAppCleanerKit

final class FileSizeCalculatorTests: XCTestCase {
    var tempDir: URL!
    var externalDir: URL!

    override func setUpWithError() throws {
        let fm = FileManager.default
        tempDir = fm.temporaryDirectory.appendingPathComponent("fsc_\(UUID().uuidString)")
        externalDir = fm.temporaryDirectory.appendingPathComponent("fsc_ext_\(UUID().uuidString)")
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: externalDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        let fm = FileManager.default
        try? fm.removeItem(at: tempDir)
        try? fm.removeItem(at: externalDir)
    }

    func testRegularFileLogicalAndAllocatedSizes() throws {
        let fileURL = tempDir.appendingPathComponent("sample.bin")
        let payload = Data(repeating: 0x41, count: 12_345)
        try payload.write(to: fileURL)

        let logical = FileSizeCalculator.size(of: fileURL, metric: .logical)
        let allocated = FileSizeCalculator.size(of: fileURL, metric: .allocated)

        XCTAssertEqual(logical, 12_345)
        XCTAssertGreaterThanOrEqual(allocated, 12_345)
    }

    func testDirectoryCountsPackageBundleContents() throws {
        let fm = FileManager.default
        let appMacOS = tempDir.appendingPathComponent("Mock.app/Contents/MacOS")
        try fm.createDirectory(at: appMacOS, withIntermediateDirectories: true)
        try Data(repeating: 0x42, count: 120_000).write(to: appMacOS.appendingPathComponent("Mock"))

        let logical = FileSizeCalculator.size(of: tempDir, metric: .logical)
        let allocated = FileSizeCalculator.size(of: tempDir, metric: .allocated)

        XCTAssertGreaterThanOrEqual(logical, 120_000)
        XCTAssertGreaterThanOrEqual(allocated, 120_000)
    }

    func testDoesNotFollowSymlinksToExternalDirectories() throws {
        let fm = FileManager.default
        try Data(repeating: 0x43, count: 100_000).write(to: externalDir.appendingPathComponent("big.bin"))
        try Data(repeating: 0x44, count: 1_000).write(to: tempDir.appendingPathComponent("local.bin"))

        let linkURL = tempDir.appendingPathComponent("ext_link")
        try fm.createSymbolicLink(at: linkURL, withDestinationURL: externalDir)

        XCTAssertEqual(FileSizeCalculator.size(of: linkURL, metric: .logical), 0)
        let total = FileSizeCalculator.size(of: tempDir, metric: .logical)
        XCTAssertEqual(total, 1_000)
    }

    func testSkipPathsExcludesSubtree() throws {
        let fm = FileManager.default
        let keepDir = tempDir.appendingPathComponent("Keep")
        let skipDir = tempDir.appendingPathComponent("Skip")
        try fm.createDirectory(at: keepDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: skipDir, withIntermediateDirectories: true)

        try Data(repeating: 0x01, count: 5_000).write(to: keepDir.appendingPathComponent("a.bin"))
        try Data(repeating: 0x02, count: 50_000).write(to: skipDir.appendingPathComponent("b.bin"))

        let total = FileSizeCalculator.size(
            of: tempDir,
            metric: .logical,
            skipPaths: [skipDir.standardized.path]
        )
        XCTAssertEqual(total, 5_000)
    }

    func testSkipHiddenFilesOption() throws {
        try Data(repeating: 0x01, count: 2_000).write(to: tempDir.appendingPathComponent("visible.bin"))
        try Data(repeating: 0x02, count: 8_000).write(to: tempDir.appendingPathComponent(".hidden.bin"))

        let skipped = FileSizeCalculator.size(of: tempDir, metric: .logical, skipHiddenFiles: true)
        let included = FileSizeCalculator.size(of: tempDir, metric: .logical, skipHiddenFiles: false)

        XCTAssertEqual(skipped, 2_000)
        XCTAssertEqual(included, 10_000)
    }
}
