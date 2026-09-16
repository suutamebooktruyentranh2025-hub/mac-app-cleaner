import XCTest
@testable import MacAppCleanerKit

final class AppProcessManagerTests: XCTestCase {
    func testNonExistentAppIsNotRunning() {
        let manager = AppProcessManager.shared
        let fakeURL = URL(fileURLWithPath: "/Applications/NonExistentTestApp12345.app")
        let isRunning = manager.isAppRunning(bundleURL: fakeURL, bundleIdentifier: "com.fake.app.test12345")
        XCTAssertFalse(isRunning)

        let processes = manager.runningProcesses(bundleURL: fakeURL, bundleIdentifier: "com.fake.app.test12345")
        XCTAssertTrue(processes.isEmpty)
    }

    func testDetectsRunningFinder() {
        let manager = AppProcessManager.shared
        let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        let isRunning = manager.isAppRunning(bundleURL: finderURL, bundleIdentifier: "com.apple.finder")
        XCTAssertTrue(isRunning)

        let processes = manager.runningProcesses(bundleURL: finderURL, bundleIdentifier: "com.apple.finder")
        XCTAssertFalse(processes.isEmpty)
    }

    func testTrashErrorDescriptionsAreInformative() {
        let runningError = TrashError.appIsRunning(appName: "TestApp", pids: [123, 456])
        XCTAssertTrue(runningError.localizedDescription.contains("TestApp"))
        XCTAssertTrue(runningError.localizedDescription.contains("123"))

        let permError = TrashError.permissionDenied(path: "/Applications/RootApp.app", message: "Yêu cầu quyền Admin")
        XCTAssertTrue(permError.localizedDescription.contains("RootApp.app"))
    }

    func testTerminateProcessesDoesNotForceQuitWhenForceIsFalse() async {
        final class MockProcess: TerminatableProcess, @unchecked Sendable {
            var isTerminated: Bool = false
            var terminateCalls: Int = 0
            var forceTerminateCalls: Int = 0
            let exitsOnGraceful: Bool

            init(exitsOnGraceful: Bool) {
                self.exitsOnGraceful = exitsOnGraceful
            }

            func terminate() -> Bool {
                terminateCalls += 1
                if exitsOnGraceful { isTerminated = true }
                return true
            }

            func forceTerminate() -> Bool {
                forceTerminateCalls += 1
                isTerminated = true
                return true
            }
        }

        let manager = AppProcessManager.shared

        let stubborn1 = MockProcess(exitsOnGraceful: false)
        let res1 = await manager.terminateProcesses([stubborn1], force: false, pollIntervalNanoseconds: 1_000_000, maxPollAttempts: 3)
        XCTAssertFalse(res1)
        XCTAssertEqual(stubborn1.terminateCalls, 1)
        XCTAssertEqual(stubborn1.forceTerminateCalls, 0)

        let stubborn2 = MockProcess(exitsOnGraceful: false)
        let res2 = await manager.terminateProcesses([stubborn2], force: true, pollIntervalNanoseconds: 1_000_000, maxPollAttempts: 3)
        XCTAssertTrue(res2)
        XCTAssertEqual(stubborn2.terminateCalls, 1)
        XCTAssertEqual(stubborn2.forceTerminateCalls, 1)

        let polite = MockProcess(exitsOnGraceful: true)
        let res3 = await manager.terminateProcesses([polite], force: true, pollIntervalNanoseconds: 1_000_000, maxPollAttempts: 3)
        XCTAssertTrue(res3)
        XCTAssertEqual(polite.terminateCalls, 1)
        XCTAssertEqual(polite.forceTerminateCalls, 0)
    }
}
