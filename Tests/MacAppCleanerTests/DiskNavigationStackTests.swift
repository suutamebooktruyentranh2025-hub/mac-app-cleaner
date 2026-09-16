import XCTest
@testable import MacAppCleanerKit

final class DiskNavigationStackTests: XCTestCase {
    private func makeDir(_ path: String, size: Int64 = 100, calculating: Bool = false) -> DiskItem {
        let url = URL(fileURLWithPath: path)
        return DiskItem(
            url: url,
            name: url.lastPathComponent.isEmpty ? path : url.lastPathComponent,
            isDirectory: true,
            size: size,
            children: [],
            isCalculatingSize: calculating
        )
    }

    func testRepeatedPushOfSameTargetNeverDuplicatesBreadcrumbs() {
        var stack = DiskNavigationStack(root: makeDir("/Users/admin"))
        let library = makeDir("/Users/admin/Library", size: 0, calculating: true)

        for _ in 0..<6 {
            stack.push(library)
        }

        XCTAssertEqual(stack.breadcrumbs.map(\.name), ["admin", "Library"])
        XCTAssertEqual(stack.history.count, 1)
        XCTAssertEqual(stack.current?.url.standardizedFileURL.path, "/Users/admin/Library")
    }

    func testPushToCurrentOrAncestorNeverDuplicates() {
        var stack = DiskNavigationStack(root: makeDir("/Users/admin"))
        stack.push(makeDir("/Users/admin/Library"))
        stack.push(makeDir("/Users/admin/Library/Caches"))

        // Pushing current is a no-op
        stack.push(makeDir("/Users/admin/Library/Caches"))
        XCTAssertEqual(stack.breadcrumbs.map(\.name), ["admin", "Library", "Caches"])

        // Pushing an ancestor truncates cleanly back to it
        stack.push(makeDir("/Users/admin"))
        XCTAssertEqual(stack.breadcrumbs.map(\.name), ["admin"])
        XCTAssertTrue(stack.history.isEmpty)
    }

    func testReplaceCurrentUpdatesInPlaceWithoutMutatingHistory() {
        var stack = DiskNavigationStack(root: makeDir("/Users/admin"))
        stack.push(makeDir("/Users/admin/Library", size: 0, calculating: true))

        let resolved = makeDir("/Users/admin/Library", size: 132_000_000_000, calculating: false)
        stack.replaceCurrent(with: resolved)

        XCTAssertEqual(stack.breadcrumbs.map(\.name), ["admin", "Library"])
        XCTAssertEqual(stack.history.map(\.name), ["admin"])
        XCTAssertEqual(stack.current?.size, 132_000_000_000)
        XCTAssertEqual(stack.current?.isCalculatingSize, false)
    }

    func testGoBackAndJumpToBreadcrumbMaintainUniqueTrail() {
        var stack = DiskNavigationStack(root: makeDir("/Users/admin"))
        let lib = makeDir("/Users/admin/Library")
        let caches = makeDir("/Users/admin/Library/Caches")
        let appA = makeDir("/Users/admin/Library/Caches/AppA")

        stack.push(lib)
        stack.push(caches)
        stack.push(appA)
        XCTAssertEqual(stack.breadcrumbs.map(\.name), ["admin", "Library", "Caches", "AppA"])

        let jumped = stack.jumpTo(url: lib.url)
        XCTAssertEqual(jumped?.name, "Library")
        XCTAssertEqual(stack.breadcrumbs.map(\.name), ["admin", "Library"])

        let back = stack.goBack()
        XCTAssertEqual(back?.name, "admin")
        XCTAssertEqual(stack.breadcrumbs.map(\.name), ["admin"])
        XCTAssertNil(stack.goBack())
    }
}
