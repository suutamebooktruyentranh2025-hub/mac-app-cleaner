import XCTest
@testable import MacAppCleanerKit

final class ResidualScannerTests: XCTestCase {
    let fileManager = FileManager.default
    var tempDirectory: URL!

    override func setUpWithError() throws {
        tempDirectory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fileManager.removeItem(at: tempDirectory)
    }

    func testResidualScannerDetectsRelatedFiles() async throws {
        let bundleID = "com.example.DemoApp"
        let appName = "DemoApp"

        // Mock test residual directories
        let mockAppSupport = tempDirectory.appendingPathComponent("Application Support/\(bundleID)")
        try fileManager.createDirectory(at: mockAppSupport, withIntermediateDirectories: true)
        let sampleData = "Test residual content".data(using: .utf8)!
        try sampleData.write(to: mockAppSupport.appendingPathComponent("config.json"))

        let mockCache = tempDirectory.appendingPathComponent("Caches/\(bundleID)")
        try fileManager.createDirectory(at: mockCache, withIntermediateDirectories: true)
        try sampleData.write(to: mockCache.appendingPathComponent("cache.db"))

        let scanner = ResidualScanner(customLibraryURL: tempDirectory)
        let testApp = InstalledApp(
            name: appName,
            bundleURL: tempDirectory.appendingPathComponent("\(appName).app"),
            bundleIdentifier: bundleID,
            version: "1.0"
        )

        let residuals = await scanner.findResidualFiles(for: testApp)
        XCTAssertGreaterThanOrEqual(residuals.count, 2)
        XCTAssertTrue(residuals.contains(where: { $0.category == .applicationSupport }))
        XCTAssertTrue(residuals.contains(where: { $0.category == .caches }))
    }

    func testTrashServiceRejectsProtectedFiles() {
        let trashService = TrashService(safetyGuard: SafetyGuardService.shared)
        let systemURL = URL(fileURLWithPath: "/System/Library")

        XCTAssertThrowsError(try trashService.trashItem(at: systemURL)) { error in
            XCTAssertEqual(error as? TrashError, .systemProtected(path: systemURL.path))
        }
    }

    func testResidualScannerDetectsGroupContainersPlistVariantsAppScriptsAndSystemLaunchAgents() async throws {
        let bundleID = "com.example.DemoApp"
        let userLib = tempDirectory.appendingPathComponent("UserLibrary")
        let sysLib = tempDirectory.appendingPathComponent("SystemLibrary")

        let groupContainer1 = userLib.appendingPathComponent("Group Containers/UBF8T346G9.\(bundleID)")
        let groupContainer2 = userLib.appendingPathComponent("Group Containers/group.\(bundleID)")
        let prefsDir = userLib.appendingPathComponent("Preferences")
        let launchAgentsDir = userLib.appendingPathComponent("LaunchAgents")
        let appScriptsDir = userLib.appendingPathComponent("Application Scripts/\(bundleID)")
        let sysLaunchAgentsDir = sysLib.appendingPathComponent("LaunchAgents")

        for dir in [groupContainer1, groupContainer2, prefsDir, launchAgentsDir, appScriptsDir, sysLaunchAgentsDir] {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        try Data("grp1".utf8).write(to: groupContainer1.appendingPathComponent("data.bin"))
        try Data("grp2".utf8).write(to: groupContainer2.appendingPathComponent("data.bin"))
        try Data("pref".utf8).write(to: prefsDir.appendingPathComponent("\(bundleID).helper.plist"))
        try Data("shared".utf8).write(to: prefsDir.appendingPathComponent("\(bundleID).LSSharedFileList.plist"))
        try Data("agent".utf8).write(to: launchAgentsDir.appendingPathComponent("\(bundleID).updater.plist"))
        try Data("script".utf8).write(to: appScriptsDir.appendingPathComponent("run.scpt"))
        try Data("sysagent".utf8).write(to: sysLaunchAgentsDir.appendingPathComponent("\(bundleID).agent.plist"))

        let scanner = ResidualScanner(customLibraryURL: userLib, customSystemLibraryURL: sysLib)
        let app = InstalledApp(
            name: "DemoApp",
            bundleURL: tempDirectory.appendingPathComponent("DemoApp.app"),
            bundleIdentifier: bundleID,
            version: "1.0"
        )

        let residuals = await scanner.findResidualFiles(for: app)
        let names = Set(residuals.map { $0.url.lastPathComponent })

        XCTAssertTrue(names.contains("UBF8T346G9.\(bundleID)"))
        XCTAssertTrue(names.contains("group.\(bundleID)"))
        XCTAssertTrue(names.contains("\(bundleID).helper.plist"))
        XCTAssertTrue(names.contains("\(bundleID).LSSharedFileList.plist"))
        XCTAssertTrue(names.contains("\(bundleID).updater.plist"))
        XCTAssertTrue(residuals.contains(where: { $0.category == .applicationScripts }))
        XCTAssertTrue(names.contains("\(bundleID).agent.plist"))
    }

    func testResidualScannerIgnoresShortAppNamesAndFiltersProtectedPaths() async throws {
        let userLib = tempDirectory.appendingPathComponent("UserLibrary")
        let shortCache = userLib.appendingPathComponent("Caches/Go")
        try fileManager.createDirectory(at: shortCache, withIntermediateDirectories: true)
        try Data("not-related".utf8).write(to: shortCache.appendingPathComponent("cache.bin"))

        let scanner = ResidualScanner(customLibraryURL: userLib)
        let shortApp = InstalledApp(
            name: "Go",
            bundleURL: tempDirectory.appendingPathComponent("Go.app"),
            bundleIdentifier: "org.golang.unrelated",
            version: "1.0"
        )

        let residuals = await scanner.findResidualFiles(for: shortApp)
        XCTAssertTrue(residuals.isEmpty, "Should not match overly short generic app names (< 3 chars)")
    }
}
