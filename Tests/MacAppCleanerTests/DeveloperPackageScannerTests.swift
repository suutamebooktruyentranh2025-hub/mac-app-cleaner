import XCTest
@testable import MacAppCleanerKit

final class DeveloperPackageScannerTests: XCTestCase {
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

    func testHomebrewScannerDetectsMockFormula() async throws {
        // Create Cellar/wget/1.21.4
        let cellarDir = tempDir.appendingPathComponent("Cellar")
        let wgetPath = cellarDir.appendingPathComponent("wget/1.21.4")
        try FileManager.default.createDirectory(at: wgetPath, withIntermediateDirectories: true)
        try "dummy binary".data(using: .utf8)!.write(to: wgetPath.appendingPathComponent("INSTALL_RECEIPT.json"))

        let scanner = HomebrewScanner(cellarPaths: [cellarDir], runBrewCLI: false)
        let libs = await scanner.scanLibraries()

        XCTAssertEqual(libs.count, 1)
        let first = libs[0]
        XCTAssertEqual(first.name, "wget")
        XCTAssertEqual(first.version, "1.21.4")
        XCTAssertEqual(first.category, .homebrew)
        XCTAssertFalse(first.isSystemProtected)
    }

    func testNodePackageScannerDetectsMockGlobalModules() async throws {
        let nodeModules = tempDir.appendingPathComponent("node_modules")
        let tsDir = nodeModules.appendingPathComponent("typescript")
        try FileManager.default.createDirectory(at: tsDir, withIntermediateDirectories: true)

        let pkgJson = """
        {
            "name": "typescript",
            "version": "5.3.3",
            "description": "TypeScript is a language for application scale JavaScript development"
        }
        """.data(using: .utf8)!
        try pkgJson.write(to: tsDir.appendingPathComponent("package.json"))

        let scanner = NodePackageScanner(searchPaths: [nodeModules])
        let libs = await scanner.scanLibraries()

        XCTAssertEqual(libs.count, 1)
        let first = libs[0]
        XCTAssertEqual(first.name, "typescript")
        XCTAssertEqual(first.version, "5.3.3")
        XCTAssertEqual(first.category, .node)
        XCTAssertEqual(first.descriptionText, "TypeScript is a language for application scale JavaScript development")
    }

    func testPythonPackageScannerDetectsMockSitePackages() async throws {
        let sitePackages = tempDir.appendingPathComponent("site-packages")
        let distInfo = sitePackages.appendingPathComponent("requests-2.31.0.dist-info")
        let pkgDir = sitePackages.appendingPathComponent("requests")
        try FileManager.default.createDirectory(at: distInfo, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)

        let metadata = """
        Metadata-Version: 2.1
        Name: requests
        Version: 2.31.0
        Summary: Python HTTP for Humans.
        """.data(using: .utf8)!
        try metadata.write(to: distInfo.appendingPathComponent("METADATA"))

        let scanner = PythonPackageScanner(searchPaths: [sitePackages])
        let libs = await scanner.scanLibraries()

        XCTAssertEqual(libs.count, 1)
        let first = libs[0]
        XCTAssertEqual(first.name, "requests")
        XCTAssertEqual(first.version, "2.31.0")
        XCTAssertEqual(first.category, .python)
        XCTAssertEqual(first.descriptionText, "Python HTTP for Humans.")
    }

    func testNodePackageScannerDetectsScopedPackages() async throws {
        let nodeModules = tempDir.appendingPathComponent("node_modules")
        let scopedDir = nodeModules.appendingPathComponent("@anthropic-ai/claude-code")
        try FileManager.default.createDirectory(at: scopedDir, withIntermediateDirectories: true)

        let pkgJson = """
        {
            "name": "@anthropic-ai/claude-code",
            "version": "1.2.3",
            "description": "Claude Code CLI"
        }
        """.data(using: .utf8)!
        try pkgJson.write(to: scopedDir.appendingPathComponent("package.json"))

        let scanner = NodePackageScanner(searchPaths: [nodeModules])
        let libs = await scanner.scanLibraries()

        XCTAssertEqual(libs.count, 1)
        XCTAssertEqual(libs[0].name, "@anthropic-ai/claude-code")
        XCTAssertEqual(libs[0].version, "1.2.3")
        XCTAssertEqual(libs[0].descriptionText, "Claude Code CLI")
        XCTAssertGreaterThan(libs[0].size, 0)
    }

    func testPythonPackageScannerAvoidsDoubleCountingStopsAtHeaderEndAndResolvesTopLevel() async throws {
        let sitePackages = tempDir.appendingPathComponent("site-packages")

        // Case 1: Metadata-only dist-info (no matching module folder) + fake Name/Version in body
        let distOnly = sitePackages.appendingPathComponent("orphan_pkg-1.0.0.dist-info")
        try FileManager.default.createDirectory(at: distOnly, withIntermediateDirectories: true)
        let bodyMetadata = """
        Metadata-Version: 2.1
        Name: orphan-pkg
        Version: 1.0.0
        Summary: Real summary

        Long description body:
        Name: FakeName
        Version: 9.9.9
        Summary: Fake summary
        """
        let bodyData = Data(bodyMetadata.utf8)
        try bodyData.write(to: distOnly.appendingPathComponent("METADATA"))

        // Case 2: Renamed package resolved via top_level.txt (PyYAML -> yaml)
        let yamlDist = sitePackages.appendingPathComponent("PyYAML-6.0.1.dist-info")
        let yamlDir = sitePackages.appendingPathComponent("yaml")
        try FileManager.default.createDirectory(at: yamlDist, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: yamlDir, withIntermediateDirectories: true)
        try Data("Metadata-Version: 2.1\nName: PyYAML\nVersion: 6.0.1\nSummary: YAML parser\n".utf8)
            .write(to: yamlDist.appendingPathComponent("METADATA"))
        try Data("yaml\n".utf8).write(to: yamlDist.appendingPathComponent("top_level.txt"))
        try Data(repeating: 0x11, count: 5_000).write(to: yamlDir.appendingPathComponent("__init__.py"))

        // Case 3: Hyphenated package resolved via underscore fallback (my-tool -> my_tool)
        let toolDist = sitePackages.appendingPathComponent("my_tool-2.0.0.dist-info")
        let toolDir = sitePackages.appendingPathComponent("my_tool")
        try FileManager.default.createDirectory(at: toolDist, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: toolDir, withIntermediateDirectories: true)
        try Data("Metadata-Version: 2.1\nName: my-tool\nVersion: 2.0.0\n".utf8)
            .write(to: toolDist.appendingPathComponent("METADATA"))
        try Data(repeating: 0x22, count: 3_000).write(to: toolDir.appendingPathComponent("__init__.py"))

        let scanner = PythonPackageScanner(searchPaths: [sitePackages])
        let libs = await scanner.scanLibraries()

        let orphan = try XCTUnwrap(libs.first(where: { $0.name == "orphan-pkg" }))
        XCTAssertEqual(orphan.version, "1.0.0")
        XCTAssertEqual(orphan.descriptionText, "Real summary")
        XCTAssertEqual(orphan.size, Int64(bodyData.count), "Should NOT double-count dist-info when module folder is missing")

        let pyyaml = try XCTUnwrap(libs.first(where: { $0.name == "PyYAML" }))
        XCTAssertGreaterThan(pyyaml.size, 5_000)

        let myTool = try XCTUnwrap(libs.first(where: { $0.name == "my-tool" }))
        XCTAssertGreaterThan(myTool.size, 3_000)
    }

    func testHomebrewScannerPicksHighestSemanticVersion() async throws {
        let cellarDir = tempDir.appendingPathComponent("Cellar")
        let pkgDir = cellarDir.appendingPathComponent("ripgrep")
        let oldVer = pkgDir.appendingPathComponent("1.9.0")
        let newVer = pkgDir.appendingPathComponent("1.21.4")
        try FileManager.default.createDirectory(at: oldVer, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: newVer, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: oldVer.appendingPathComponent("README"))
        try Data("new".utf8).write(to: newVer.appendingPathComponent("README"))

        let scanner = HomebrewScanner(cellarPaths: [cellarDir], runBrewCLI: false)
        let libs = await scanner.scanLibraries()

        XCTAssertEqual(libs.count, 1)
        XCTAssertEqual(libs[0].version, "1.21.4")
    }

    func testPythonPackageScannerIgnoresPathTraversalInTopLevelTxt() async throws {
        let sitePackages = tempDir.appendingPathComponent("site-packages")
        let outsideFile = tempDir.appendingPathComponent("secret.bin")
        try Data(repeating: 0x99, count: 50_000).write(to: outsideFile)

        let distInfo = sitePackages.appendingPathComponent("evil-1.0.0.dist-info")
        try FileManager.default.createDirectory(at: distInfo, withIntermediateDirectories: true)
        let metadata = Data("Metadata-Version: 2.1\nName: evil\nVersion: 1.0.0\n".utf8)
        try metadata.write(to: distInfo.appendingPathComponent("METADATA"))
        let topLevel = Data("../secret.bin\n/etc\n".utf8)
        try topLevel.write(to: distInfo.appendingPathComponent("top_level.txt"))

        let scanner = PythonPackageScanner(searchPaths: [sitePackages])
        let libs = await scanner.scanLibraries()

        let evil = try XCTUnwrap(libs.first(where: { $0.name == "evil" }))
        XCTAssertEqual(evil.size, Int64(metadata.count + topLevel.count), "Traversal entries in top_level.txt must be ignored")
    }
}
