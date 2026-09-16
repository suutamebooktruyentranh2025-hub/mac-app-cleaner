import XCTest
@testable import MacAppCleanerKit

@MainActor
private final class MockReopenableWindow: ReopenableWindow {
    let canBecomeMain: Bool
    let isMiniaturized: Bool
    private(set) var deminiaturizeCalled = false
    private(set) var makeKeyAndOrderFrontCalled = false

    init(canBecomeMain: Bool, isMiniaturized: Bool = false) {
        self.canBecomeMain = canBecomeMain
        self.isMiniaturized = isMiniaturized
    }

    func deminiaturize(_ sender: Any?) {
        deminiaturizeCalled = true
    }

    func makeKeyAndOrderFront(_ sender: Any?) {
        makeKeyAndOrderFrontCalled = true
    }
}

@MainActor
final class AppLifecycleCoordinatorTests: XCTestCase {
    func testShouldTerminateAfterLastWindowClosedIsTrue() {
        XCTAssertTrue(AppLifecycleCoordinator.shouldTerminateAfterLastWindowClosed)
    }

    func testHandleReopenRestoresMiniaturizedMainWindow() {
        let window = MockReopenableWindow(canBecomeMain: true, isMiniaturized: true)
        var activateCount = 0
        var openCount = 0

        let result = AppLifecycleCoordinator.handleReopen(
            windows: [window],
            hasVisibleWindows: false,
            activate: { activateCount += 1 },
            openMainWindow: { openCount += 1 }
        )

        XCTAssertFalse(result)
        XCTAssertTrue(window.deminiaturizeCalled)
        XCTAssertTrue(window.makeKeyAndOrderFrontCalled)
        XCTAssertEqual(activateCount, 1)
        XCTAssertEqual(openCount, 0)
    }

    func testHandleReopenBringsHiddenMainWindowToFront() {
        let window = MockReopenableWindow(canBecomeMain: true, isMiniaturized: false)
        var activateCount = 0
        var openCount = 0

        let result = AppLifecycleCoordinator.handleReopen(
            windows: [window],
            hasVisibleWindows: false,
            activate: { activateCount += 1 },
            openMainWindow: { openCount += 1 }
        )

        XCTAssertFalse(result)
        XCTAssertFalse(window.deminiaturizeCalled)
        XCTAssertTrue(window.makeKeyAndOrderFrontCalled)
        XCTAssertEqual(activateCount, 1)
        XCTAssertEqual(openCount, 0)
    }

    func testHandleReopenOpensNewWindowWhenOnlyNonMainWindowsExist() {
        let systemBarWindow = MockReopenableWindow(canBecomeMain: false, isMiniaturized: false)
        var activateCount = 0
        var openCount = 0

        let result = AppLifecycleCoordinator.handleReopen(
            windows: [systemBarWindow],
            hasVisibleWindows: false,
            activate: { activateCount += 1 },
            openMainWindow: { openCount += 1 }
        )

        XCTAssertTrue(result)
        XCTAssertFalse(systemBarWindow.deminiaturizeCalled)
        XCTAssertFalse(systemBarWindow.makeKeyAndOrderFrontCalled)
        XCTAssertEqual(activateCount, 1)
        XCTAssertEqual(openCount, 1)
    }

    func testHandleReopenOpensNewWindowWhenNoWindowsExist() {
        var activateCount = 0
        var openCount = 0

        let result = AppLifecycleCoordinator.handleReopen(
            windows: [],
            hasVisibleWindows: false,
            activate: { activateCount += 1 },
            openMainWindow: { openCount += 1 }
        )

        XCTAssertTrue(result)
        XCTAssertEqual(activateCount, 1)
        XCTAssertEqual(openCount, 1)
    }

    func testHandleReopenWithVisibleWindowsActivatesWithoutReopening() {
        let window = MockReopenableWindow(canBecomeMain: true, isMiniaturized: true)
        var activateCount = 0
        var openCount = 0

        let result = AppLifecycleCoordinator.handleReopen(
            windows: [window],
            hasVisibleWindows: true,
            activate: { activateCount += 1 },
            openMainWindow: { openCount += 1 }
        )

        XCTAssertTrue(result)
        XCTAssertFalse(window.deminiaturizeCalled)
        XCTAssertFalse(window.makeKeyAndOrderFrontCalled)
        XCTAssertEqual(activateCount, 1)
        XCTAssertEqual(openCount, 0)
    }
}
