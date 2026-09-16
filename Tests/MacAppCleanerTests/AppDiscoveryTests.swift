import XCTest
@testable import MacAppCleanerKit

final class AppDiscoveryTests: XCTestCase {
    func testDiscoverAppsFindsSystemAndThirdPartyApps() async {
        let service = AppDiscoveryService()
        let apps = await service.discoverInstalledApps()

        XCTAssertFalse(apps.isEmpty, "Should discover installed applications on this Mac")

        // Should find standard apps like Safari or Calculator or Terminal
        let hasCoreApp = apps.contains {
            $0.name.contains("Safari") ||
            $0.name.contains("Calculator") ||
            $0.bundleIdentifier == "com.apple.Safari" ||
            $0.bundleIdentifier == "com.apple.calculator"
        }
        XCTAssertTrue(hasCoreApp, "Should discover standard macOS applications")
    }

    func testDiscoversNestedAppsDeduplicatesSymlinksAndHandlesMissingExecutable() async throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("apps_\(UUID().uuidString)")
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        func makeMockApp(at appURL: URL, name: String, bundleID: String, executableName: String? = nil, magicBytes: [UInt8]? = nil) throws {
            let contents = appURL.appendingPathComponent("Contents")
            let macOS = contents.appendingPathComponent("MacOS")
            try fm.createDirectory(at: macOS, withIntermediateDirectories: true)

            var plist: [String: Any] = [
                "CFBundleName": name,
                "CFBundleIdentifier": bundleID,
                "CFBundleShortVersionString": "1.0"
            ]
            if let executableName {
                plist["CFBundleExecutable"] = executableName
                var data = Data(magicBytes ?? [])
                data.append(Data(repeating: 0x00, count: 4096))
                try data.write(to: macOS.appendingPathComponent(executableName))
            }
            let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try plistData.write(to: contents.appendingPathComponent("Info.plist"))
        }

        let topApp = tempDir.appendingPathComponent("TopApp.app")
        try makeMockApp(
            at: topApp,
            name: "TopApp",
            bundleID: "com.test.top",
            executableName: nil
        )

        let utilitiesDir = tempDir.appendingPathComponent("Utilities")
        try fm.createDirectory(at: utilitiesDir, withIntermediateDirectories: true)
        let nestedApp = utilitiesDir.appendingPathComponent("NestedTool.app")
        // FAT64 magic 0xCAFEBABF (big-endian bytes: CA FE BA BF)
        try makeMockApp(
            at: nestedApp,
            name: "NestedTool",
            bundleID: "com.test.nested",
            executableName: "NestedTool",
            magicBytes: [0xCA, 0xFE, 0xBA, 0xBF, 0x00, 0x00, 0x00, 0x02]
        )

        // Symlink duplicate of TopApp
        let symlinkDup = tempDir.appendingPathComponent("TopAppAlias.app")
        try fm.createSymbolicLink(at: symlinkDup, withDestinationURL: topApp)

        let service = AppDiscoveryService(searchDirectories: [tempDir])
        let discovered = await service.discoverInstalledApps()

        XCTAssertEqual(discovered.count, 2, "Should discover top + nested app and deduplicate symlink")
        let top = try XCTUnwrap(discovered.first(where: { $0.bundleIdentifier == "com.test.top" }))
        let nested = try XCTUnwrap(discovered.first(where: { $0.bundleIdentifier == "com.test.nested" }))

        XCTAssertEqual(top.architecture, .unknown)
        XCTAssertEqual(nested.architecture, .universal)
        XCTAssertGreaterThanOrEqual(nested.appSize, 4096)
    }
}
